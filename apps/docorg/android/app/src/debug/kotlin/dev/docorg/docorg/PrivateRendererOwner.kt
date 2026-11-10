package dev.docorg.docorg

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.*
import java.io.Closeable
import java.util.concurrent.TimeoutException

/** Main-thread-only one-job ownership. A close result is delivered only after
 * Binder death, including timeout/error paths. Unbind alone is not proof that
 * a native decoder has stopped or released its remote descriptor copies.
 */
class PrivateRendererOwner(private val context: Context) {
    data class Frame(val pixels: ParcelFileDescriptor, val width: Int, val height: Int,
        val pages: Int, val page: Int, val isolatedPid: Int, val isolatedUid: Int) : Closeable {
        override fun close() = pixels.close()
    }
    private val main = Handler(Looper.getMainLooper())
    private var remote: Messenger? = null
    private var binder: IBinder? = null
    private var bound = false
    private var used = false
    private var revoked = false
    private var dead = false
    private var awaitingDeath = false
    private var response: ((Frame?, Exception?) -> Unit)? = null
    private val closing = mutableListOf<(Exception?) -> Unit>()
    private var frame: Frame? = null
    private var request: Message? = null
    private var input: ParcelFileDescriptor? = null
    private val death = IBinder.DeathRecipient { main.post { died() } }
    private val replies = Messenger(Handler(Looper.getMainLooper()) { message ->
        var pixels: ParcelFileDescriptor? = null
        try {
            @Suppress("DEPRECATION")
            val supplied = message.data.getParcelable<ParcelFileDescriptor>("pixels")
            pixels = supplied
            if (revoked || response == null) supplied?.close()
            else {
                if(message.what != 3 || supplied == null) {
                    android.util.Log.i("DocSafeViewDebug", "RENDER_REFUSED phase=${message.arg1}")
                    throw java.io.IOException("Private renderer refused stage ${message.arg1}")
                }
                val width = message.data.getInt("width"); val height = message.data.getInt("height")
                val pages = message.data.getInt("pages"); val page = message.data.getInt("page")
                val pid = message.data.getInt("pid"); val uid = message.data.getInt("uid")
                require(width in 1..1440 && height in 1..1440 && width.toLong()*height <= 2_000_000)
                require(pages in 1..100 && page in 0 until pages && pid > 0 && pid != android.os.Process.myPid())
                require(uid != android.os.Process.myUid() && message.sendingUid == uid) { "Private frame sender mismatch" }
                require(android.system.Os.fstat(supplied.fileDescriptor).st_size == width.toLong()*height*4)
                require((android.system.Os.fcntlInt(supplied.fileDescriptor,1034,0) and 15) == 15)
                val result = Frame(supplied,width,height,pages,page,pid,uid); frame = result
                main.removeCallbacks(renderTimeout)
                val callback = response; response = null; callback?.invoke(result,null)
            }
        } catch (failure: Exception) {
            try { pixels?.close() } catch (_: Exception) { }
            fail(failure)
        }
        true
    })
    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, service: IBinder) {
            binder = service; remote = Messenger(service)
            awaitingDeath=true
            try {
                service.linkToDeath(death,0)
                if (revoked) cancelRemote()
                else {
                    remote!!.send(request ?: error("Missing private render job"))
                    input?.close(); input = null; request = null
                }
            } catch (error: Exception) { fail(error); if (!service.isBinderAlive) died() }
        }
        override fun onServiceDisconnected(name: ComponentName) { disconnected() }
        override fun onBindingDied(name: ComponentName) { disconnected() }
        override fun onNullBinding(name: ComponentName) { fail(IllegalStateException("No private renderer")); died() }
    }
    private val renderTimeout = Runnable { fail(TimeoutException("Private render timed out")) }
    private fun disconnected() {
        // Binding loss/package replacement is not itself a decoder-death proof.
        if(binder == null || binder?.isBinderAlive == false) died()
        else fail(IllegalStateException("Private render binding lost"))
    }
    private val closeTimeout = Runnable {
        // Keep failed ownership for an explicit retry/death callback. Never
        // report cleanup success merely because a timeout or unbind occurred.
        val callbacks = closing.toList(); closing.clear()
        callbacks.forEach { it(TimeoutException("Private renderer cleanup pending")) }
    }
    private fun checkThread() { check(Looper.myLooper() == Looper.getMainLooper()) }

    fun render(source: ParcelFileDescriptor, bytes: Long, kind: String, page: Int,
        complete: (Frame?, Exception?) -> Unit) {
        checkThread(); check(!used && !revoked); used = true
        require(bytes in 1..dev.docorg.docorg.view.ExperimentalPrivateViewBuffer.MAX_BYTES)
        require(kind in setOf("auto","image/png","image/jpeg","application/pdf") && page in 0..99)
        response = complete
        // Own a fresh reference; caller retains its source descriptor owner.
        input = ParcelFileDescriptor.dup(source.fileDescriptor)
        request = Message.obtain(null,1).apply { replyTo = replies; data = Bundle().apply {
            putParcelable("input",input); putLong("bytes",bytes); putString("kind",kind); putInt("page",page)
        } }
        try {
            bound = context.bindService(Intent(context,PrivateRendererService::class.java),connection,Context.BIND_AUTO_CREATE)
            check(bound) { "Private renderer bind failed" }
            main.postDelayed(renderTimeout,10000)
        } catch (error: Exception) { fail(error) }
    }
    private fun fail(error: Exception) {
        android.util.Log.i("DocSafeViewDebug", "RENDER_FAILURE type=${error.javaClass.simpleName}")
        val callback = response; response = null
        close { cleanup -> callback?.invoke(null,cleanup ?: error) }
    }
    fun close(complete: (Exception?) -> Unit) {
        checkThread(); revoked = true; main.removeCallbacks(renderTimeout)
        try { frame?.close(); frame = null; input?.close(); input = null; request = null }
        catch (error: Exception) { complete(error); return }
        if (dead && bound) {
            try { context.unbindService(connection); bound = false }
            catch (error: Exception) { complete(error); return }
        }
        if (!bound && !awaitingDeath) { complete(null); return }
        closing.add(complete); main.removeCallbacks(closeTimeout); main.postDelayed(closeTimeout,5000)
        cancelRemote()
    }
    private fun cancelRemote() {
        try { remote?.send(Message.obtain(null,2)) }
        catch (_: Exception) { if (binder?.isBinderAlive == false) died() }
        // Remove the keeping-alive binding as well as asking the service to
        // terminate. Still retain the Binder/death recipient and await actual
        // death; unbind alone is NEVER acknowledged as completed cleanup.
        if(bound && binder!=null) {
            try {context.unbindService(connection);bound=false}
            catch (_: Exception) { /* Keep exact binding ownership for retry. */ }
        }
    }
    private fun died() {
        checkThread(); if (dead) return
        dead = true; revoked = true; awaitingDeath=false
        main.removeCallbacks(renderTimeout); main.removeCallbacks(closeTimeout)
        try { binder?.unlinkToDeath(death,0) } catch (_: java.util.NoSuchElementException) { }
        binder = null; remote = null
        var failure: Exception? = null
        try { frame?.close(); frame = null; input?.close(); input = null; request = null }
        catch (error: Exception) { failure = error }
        if (bound) { try { context.unbindService(connection); bound = false } catch(error: Exception) { failure = error } }
        val callback = response; response = null
        callback?.invoke(null,failure ?: IllegalStateException("Private renderer stopped"))
        val callbacks = closing.toList(); closing.clear(); callbacks.forEach { it(failure) }
    }
}
