package dev.docorg.docorg

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.*
import dev.docorg.docorg.index.DocSafeIndexService
import dev.docorg.docorg.index.IndexWire
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/** One wallet's private index process. Main-thread control, bounded serial data
 * requests and independent STOP. No root key or authoritative document IO.
 * After an endpoint is observed, close requires exact Binder death and local
 * join. Before any endpoint/key transfer, confirmed unbind/refusal releases only
 * the pending binding; it does not claim an unobserved process died. */
internal class IndexWorkerOwner(
    private val context: Context,
    generation: Long,
    scope: String,
    private val checkCurrent: () -> Unit,
) {
    companion object {
        // Main-thread process slot, retained even across Activity replacement.
        private var activeOwner: IndexWorkerOwner? = null
    }
    private val main = Handler(Looper.getMainLooper())
    private val buffers = Any()
    private val dataWorker = Executors.newSingleThreadExecutor()
    private val controlWorker = Executors.newSingleThreadExecutor()
    private val identity = IndexWire.Identity(generation, UUID.randomUUID().toString(), scope, Binder())
    private var binder: IBinder? = null
    private var bound = false
    private var used = false
    private var booted = false
    private var booting = false
    private var busy = false
    private var stopSent = false
    private var joining = false
    private var joined = false
    @Volatile private var revoked = false
    @Volatile private var dead = false
    private var awaitingDeath = false
    private var sequence = 0L
    private var cacheId: String? = null
    private var keyTransfer: ByteArray? = null
    private val inputs = mutableSetOf<ByteArray>()
    private val outputs = mutableSetOf<ByteArray>()
    private var opening: ((Exception?) -> Unit)? = null
    private var pendingCommand: ((Int, ByteArray?, Exception?) -> Unit)? = null
    private val closing = mutableListOf<(Exception?) -> Unit>()
    private val death = IBinder.DeathRecipient { main.post { died() } }
    private val connectTimeout = Runnable { failOpen(TimeoutException("Index connection timed out")) }
    private val closeTimeout = Runnable {
        val callbacks = closing.toList(); closing.clear()
        callbacks.forEach { callback -> try { callback(TimeoutException("Index worker cleanup pending")) } catch (_: Exception) { } }
    }
    private fun thread() { check(Looper.myLooper() == Looper.getMainLooper()) }
    private fun wipe() = synchronized(buffers) {
        keyTransfer?.fill(0); keyTransfer = null
        inputs.forEach { it.fill(0) }; inputs.clear()
        outputs.forEach { it.fill(0) }; outputs.clear()
    }
    init {
        thread()
        check(activeOwner == null) { "Previous index owner has not joined" }
        activeOwner = this
    }
    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, service: IBinder) {
            thread()
            if (binder != null) { failOpen(IllegalStateException("Index binding replaced")); return }
            binder = service; awaitingDeath = true
            try {
                service.linkToDeath(death, 0)
                booting = true
                dataWorker.execute {
                    var error: Exception? = null
                    try { check(rpc(service, IndexWire.BOOT, 0, allowRevoked = true).first == IndexWire.OK) { "Index owner refused" } }
                    catch (failure: Exception) { error = failure }
                    main.post {
                        booting = false
                        if (error != null) failOpen(error!!)
                        else { booted = true; if (revoked) stopRemote() else openDatabase(service) }
                    }
                }
            } catch (error: Exception) { failOpen(error); if (!service.isBinderAlive) died() }
        }
        override fun onServiceDisconnected(name: ComponentName) = disconnected()
        override fun onBindingDied(name: ComponentName) = disconnected()
        override fun onNullBinding(name: ComponentName) { failOpen(IllegalStateException("Index service absent")) }
    }
    private fun disconnected() {
        thread()
        if (binder != null && binder?.isBinderAlive == false) died()
        else failOpen(IllegalStateException("Index binding lost"))
    }
    /** Takes ownership of transferredKey, including rejected calls. */
    fun open(id: String, transferredKey: ByteArray, complete: (Exception?) -> Unit) {
        thread()
        if (used || revoked) {
            transferredKey.fill(0)
            complete(IllegalStateException("Index owner is one-shot"))
            return
        }
        try {
            require(id.matches(Regex("[0-9a-f]{32}")) && transferredKey.size == 32)
            checkCurrent(); used = true; cacheId = id; opening = complete
            synchronized(buffers) { keyTransfer = transferredKey.copyOf() }
            // Register state before framework admission; no key can leave before BOOT.
            bound = true // An exceptional framework reply is still owned/uncertain.
            bound = context.bindService(Intent(context, DocSafeIndexService::class.java), connection, Context.BIND_AUTO_CREATE)
            check(bound) { "Index bind refused" }
            main.postDelayed(connectTimeout, 5000)
        } catch (error: Exception) {
            transferredKey.fill(0)
            if (opening == null) complete(error) else failOpen(error)
        }
        finally { transferredKey.fill(0) }
    }
    private fun openDatabase(remote: IBinder) {
        dataWorker.execute {
            var error: Exception? = null
            try {
                checkCurrent()
                val result = rpc(remote, IndexWire.OPEN, ++sequence) { data ->
                    data.writeString(cacheId)
                    val key = keyTransfer ?: error("Index transfer revoked")
                    data.writeByteArray(key)
                }
                check(result.first == IndexWire.OK && result.second == null) { "Index database unavailable" }
            } catch (failure: Exception) { error = failure }
            finally { synchronized(buffers) { keyTransfer?.fill(0); keyTransfer = null } }
            main.post {
                main.removeCallbacks(connectTimeout)
                if (error != null || revoked) failOpen(error ?: IllegalStateException("Index opening revoked"))
                else {
                    try { checkCurrent(); val done = opening; opening = null; done?.invoke(null) }
                    catch (failure: Exception) { failOpen(failure) }
                }
            }
        }
    }
    /** Exactly one data operation. Caller retains its own input buffers. */
    fun command(code: Int, first: ByteArray? = null, second: ByteArray? = null,
        kind: Int = 0, counts: LongArray? = null,
        complete: (Int, ByteArray?, Exception?) -> Unit) {
        thread(); checkCurrent()
        check(used && booted && opening == null && !busy && !revoked && !dead)
        require(code in IndexWire.BEGIN..IndexWire.QUERY)
        val remote = binder ?: error("Index owner absent")
        require((first?.size ?: 0) <= IndexWire.MAX_BYTES && (second?.size ?: 0) <= 4096)
        if (code == IndexWire.FINISH) require(counts?.size == 3)
        val a = first?.copyOf(); val b = second?.copyOf(); val sizes = counts?.copyOf()
        synchronized(buffers) { if (a != null) inputs.add(a); if (b != null) inputs.add(b) }
        busy = true; pendingCommand = complete; val request = ++sequence
        dataWorker.execute {
            var status = IndexWire.INTERRUPTED; var bytes: ByteArray? = null; var failure: Exception? = null
            try {
                checkCurrent()
                val response = rpc(remote, code, request) { data ->
                    when(code) {
                        IndexWire.BEGIN -> { data.writeByteArray(a); data.writeByteArray(b) }
                        IndexWire.PUT, IndexWire.ADMIT -> data.writeByteArray(a)
                        IndexWire.REMOVE -> { data.writeInt(kind); data.writeByteArray(a) }
                        IndexWire.FINISH -> sizes!!.forEach(data::writeLong)
                        IndexWire.QUERY -> { data.writeByteArray(a); data.writeByteArray(b) }
                        IndexWire.FLUSH -> Unit
                    }
                }
                status = response.first; bytes = response.second
                synchronized(buffers) {
                    if (revoked) { bytes?.fill(0); bytes = null; status = IndexWire.INTERRUPTED }
                    else if (bytes != null) outputs.add(bytes!!)
                }
            } catch (error: Exception) { failure = error }
            finally { synchronized(buffers) { a?.fill(0); b?.fill(0); if(a!=null)inputs.remove(a); if(b!=null)inputs.remove(b) } }
            val delivered = main.post {
                busy = false; val done = pendingCommand; pendingCommand = null
                var error = failure
                try { check(!revoked && !dead) { "Index response revoked" }; checkCurrent() }
                catch (invalid: Exception) {
                    status = IndexWire.INTERRUPTED; error = invalid
                    synchronized(buffers) { bytes?.let { it.fill(0); outputs.remove(it) }; bytes = null }
                }
                try { done?.invoke(status, bytes, error) }
                finally { synchronized(buffers) { bytes?.let { it.fill(0); outputs.remove(it) } } }
            }
            if (!delivered) synchronized(buffers) { bytes?.let { it.fill(0); outputs.remove(it) } }
        }
    }
    private fun rpc(remote: IBinder, code: Int, request: Long,
        allowRevoked: Boolean = false, fields: (Parcel) -> Unit = {}): Pair<Int, ByteArray?> {
        val data = Parcel.obtain(); val reply = Parcel.obtain()
        try {
            synchronized(buffers) {
                check(!revoked || allowRevoked)
                data.writeInterfaceToken(IndexWire.TOKEN); identity.write(data)
                if (code in IndexWire.OPEN..IndexWire.QUERY) data.writeLong(request)
                fields(data)
            }
            check(remote.transact(code, data, reply, 0)) { "Index RPC unsupported" }
            reply.readException(); val status = reply.readInt()
            require(status in IndexWire.OK..IndexWire.INCOMPLETE)
            val bytes = IndexWire.bytes(reply, IndexWire.MAX_BYTES, true)
            try {
                IndexWire.end(reply)
                require(code == IndexWire.QUERY || bytes == null) { "Unexpected index payload" }
            } catch (error: Exception) { bytes?.fill(0); throw error }
            return status to bytes
        } finally { data.recycle(); reply.recycle() }
    }
    private fun failOpen(error: Exception) {
        thread(); main.removeCallbacks(connectTimeout)
        val done = opening; opening = null
        close { cleanup -> done?.invoke(cleanup ?: error) }
    }
    fun close(complete: (Exception?) -> Unit) {
        thread(); revoked = true; main.removeCallbacks(connectTimeout); wipe()
        if (joined) { complete(null); return }
        closing.add(complete)
        val pendingOpen = opening; opening = null
        if(pendingOpen!=null)closing.add { error -> pendingOpen(error ?: IllegalStateException("Index opening revoked")) }
        val pendingData = pendingCommand; pendingCommand = null; busy = false
        try { pendingData?.invoke(IndexWire.INTERRUPTED, null, IllegalStateException("Index request revoked")) }
        catch (_: Exception) { /* A consumer cannot defeat cleanup. */ }
        main.removeCallbacks(closeTimeout); main.postDelayed(closeTimeout, 5000)
        if (binder == null && !booting && !awaitingDeath) {
            if (bound) {
                try { context.unbindService(connection); bound = false }
                catch (_: IllegalArgumentException) { bound = false } // Framework confirms no registered connection.
                catch (error: Exception) {
                    val callbacks = closing.toList(); closing.clear()
                    callbacks.forEach { callback -> try { callback(error) } catch (_: Exception) { } }
                    return // Retain uncertain admission for an explicit retry/late callback.
                }
            }
            dead = true; join(); return // No endpoint/key ever admitted.
        }
        if (dead) join() else if (!booting) stopRemote()
        // A late connection/BOOT reply still reaches stopRemote without a key.
    }
    private fun stopRemote() {
        thread(); if (stopSent || dead || booting) return
        val remote = binder ?: return; stopSent = true
        controlWorker.execute {
            try { rpc(remote, IndexWire.STOP, 0, allowRevoked = true).second?.fill(0) }
            catch (_: Exception) { /* Exact Binder death remains required. */ }
            finally { main.post { stopSent = false } } // A failed STOP can be explicitly retried.
        }
        if (bound) try { context.unbindService(connection); bound = false }
        catch (_: Exception) { /* Retain exact binding for cleanup retry. */ }
    }
    private fun died() {
        thread(); dead = true; revoked = true; awaitingDeath = false; wipe()
        main.removeCallbacks(connectTimeout)
        try { binder?.unlinkToDeath(death, 0) } catch (_: java.util.NoSuchElementException) { }
        binder = null
        val done = opening; opening = null
        if(done!=null)closing.add { error -> done(error ?: IllegalStateException("Index worker stopped")) }
        val request = pendingCommand; pendingCommand = null; busy = false
        try { request?.invoke(IndexWire.INTERRUPTED, null, IllegalStateException("Index worker stopped")) }
        catch (_: Exception) { }
        join()
    }
    private fun join() {
        thread(); if (joining || joined || !dead || awaitingDeath) return
        if (bound) try { context.unbindService(connection); bound = false }
        catch (_: Exception) { return }
        joining = true; dataWorker.shutdownNow(); controlWorker.shutdownNow()
        Thread({
            val stopped = dataWorker.awaitTermination(5, TimeUnit.SECONDS) && controlWorker.awaitTermination(5, TimeUnit.SECONDS)
            main.post {
                joining = false
                if (stopped) {
                    joined = true
                    if(activeOwner === this) activeOwner = null
                    main.removeCallbacks(closeTimeout)
                    val callbacks = closing.toList(); closing.clear()
                    callbacks.forEach { callback -> try { callback(null) } catch (_: Exception) { } }
                }
            }
        }, "DocSafe-index-join").start()
    }
}
