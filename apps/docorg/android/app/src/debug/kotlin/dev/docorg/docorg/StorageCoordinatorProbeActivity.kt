package dev.docorg.docorg

import android.app.Activity
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.*
import android.system.Os
import android.system.OsConstants
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import java.io.ByteArrayInputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Debug-only Android API 26+ adapter. Never touches wallet data or keys. */
internal object StorageProofIo {
    fun sync(directory: Path) {
        val fd = Os.open(directory.toString(), OsConstants.O_RDONLY or
            OsConstants.O_CLOEXEC or OsConstants.O_NOFOLLOW, 0)
        try {
            check(OsConstants.S_ISDIR(Os.fstat(fd).st_mode))
            Os.fsync(fd)
        } finally { Os.close(fd) }
    }
    fun acquire(root: Path) = ExperimentalStorageCoordinator.acquire(root, ::sync)
}

/** A separate same-UID process tests OS exclusion, not just a JVM singleton. */
class StorageCoordinatorContenderService : Service() {
    private lateinit var worker: HandlerThread
    private lateinit var messenger: Messenger
    override fun onCreate() {
        super.onCreate()
        worker = HandlerThread("DocSafe storage contender").apply { start() }
        messenger = Messenger(object : Handler(worker.looper) {
            override fun handleMessage(message: Message) {
                if (Build.VERSION.SDK_INT < 26 || message.sendingUid != applicationInfo.uid) return
                var result = "ERROR"
                try {
                    val name = message.data.getString("fixture") ?: throw IOException("No fixture")
                    check(name.matches(Regex("docsafe-coordinator-[A-Za-z0-9-]+")))
                    val parent = noBackupFilesDir.canonicalFile.toPath()
                    val root = parent.resolve(name)
                    check(root.parent == parent)
                    try { StorageProofIo.acquire(root).use { result = "ACQUIRED" } }
                    catch (error: IOException) { result = "DENIED" }
                } catch (_: Exception) { result = "ERROR" }
                val response = Message.obtain().apply {
                    what = message.what
                    data = Bundle().apply { putString("result", result) }
                }
                try { message.replyTo?.send(response) } catch (_: RemoteException) { }
            }
        })
    }
    override fun onBind(intent: Intent) = messenger.binder
    override fun onDestroy() { worker.quitSafely(); super.onDestroy() }
}

class StorageCoordinatorProbeActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var button: Button
    private var remote: Messenger? = null
    private val connected = CountDownLatch(1)
    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            remote = Messenger(binder)
            connected.countDown()
        }
        override fun onServiceDisconnected(name: ComponentName) { remote = null }
    }
    private var bound = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply {
            textSize = 16f
            text = "Synthetic process coordination/publication test. No documents or keys."
        }
        button = Button(this).apply {
            text = "Start coordination test"
            isEnabled = Build.VERSION.SDK_INT >= 26
            setOnClickListener { runProof() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 32, 32, 32)
            addView(status); addView(button)
        })
        if (Build.VERSION.SDK_INT >= 26) bound = bindService(
            Intent(this, StorageCoordinatorContenderService::class.java), connection, Context.BIND_AUTO_CREATE)
        if (Build.VERSION.SDK_INT >= 26 && intent.getBooleanExtra("runSynthetic", false)) {
            button.post { runProof() }
        }
        if (Build.VERSION.SDK_INT >= 26 && intent.hasExtra("crashStep")) {
            button.post { runCrashProof(intent.getStringExtra("crashStep"), false) }
        } else if (Build.VERSION.SDK_INT >= 26 && intent.getBooleanExtra("checkCrash", false)) {
            button.post { runCrashProof(null, true) }
        }
    }

    private fun contender(root: Path): String {
        check(connected.await(10, TimeUnit.SECONDS)) { "Contender unavailable" }
        val done = CountDownLatch(1)
        var result = "ERROR"
        val reply = Messenger(object : Handler(Looper.getMainLooper()) {
            override fun handleMessage(message: Message) {
                result = message.data.getString("result") ?: "ERROR"
                done.countDown()
            }
        })
        remote!!.send(Message.obtain().apply {
            what = 1
            replyTo = reply
            data = Bundle().apply { putString("fixture", root.fileName.toString()) }
        })
        check(done.await(10, TimeUnit.SECONDS)) { "Contender timed out" }
        return result
    }

    private fun runProof() {
        button.isEnabled = false
        status.text = "Checking process coordination and publication…"
        Thread {
            var root: Path? = null
            var result: String
            try {
                root = Files.createTempDirectory(noBackupFilesDir.canonicalFile.toPath(),
                    "docsafe-coordinator-").toRealPath()
                val fixture = root
                val oldId = "00000000000000000000000000000001"
                val newId = "00000000000000000000000000000002"
                val oldBytes = byteArrayOf(1, 2, 3)
                val newBytes = ByteArray(128 * 1024) { (it % 251).toByte() }
                StorageProofIo.acquire(fixture).use { lease ->
                    check(contender(fixture) == "DENIED")
                    lease.publish(oldId, ByteArrayInputStream(oldBytes), null, oldId.toByteArray(), {}, {})
                    check(String(lease.readHead()) == oldId)
                    lease.readObject(oldId).use { check(it.readBytes().contentEquals(oldBytes)) }
                    // Simulated interrupted publication retains old committed head.
                    var interruptedAfterClose = false
                    try {
                        lease.publish(newId, ByteArrayInputStream(newBytes), oldId.toByteArray(),
                            newId.toByteArray(), {}, { step ->
                                if (step == "object_closed") {
                                    interruptedAfterClose = true
                                    throw IOException("Synthetic interruption")
                                }
                            })
                        error("Expected interruption")
                    } catch (_: IOException) { }
                    check(interruptedAfterClose)
                    check(String(lease.readHead()) == oldId)
                    lease.readObject(newId).use { check(it.readBytes().contentEquals(newBytes)) }
                    lease.recoverTemporary {
                        check(String(lease.readHead()) == oldId)
                        lease.readObject(oldId).use { check(it.readBytes().contentEquals(oldBytes)) }
                    }
                }
                check(contender(fixture) == "ACQUIRED")
                result = "PASS: separate-process exclusion, publication, interrupted publication and recovery. Synthetic bytes only; no process-death or power-loss claim."
            } catch (error: Exception) {
                android.util.Log.e("DocSafeStorageProof", "Synthetic coordination failure", error)
                result = "INCONCLUSIVE: ${error.javaClass.simpleName}. No wallet data was used."
            }
            try {
                // Only direct children of this newly created synthetic fixture.
                root?.let { fixture ->
                    Files.newDirectoryStream(fixture).use { entries ->
                        for (entry in entries) {
                            check(Files.isRegularFile(entry, LinkOption.NOFOLLOW_LINKS))
                            Files.delete(entry)
                        }
                    }
                    Files.delete(fixture)
                }
            } catch (_: Exception) { result = "INCONCLUSIVE: synthetic fixture cleanup failed." }
            android.util.Log.i("DocSafeStorageProof", result)
            runOnUiThread {
                if (!isFinishing && !isDestroyed) { status.text = result; button.isEnabled = true }
            }
        }.start()
    }

    /** Controlled process-stop fixture. Never accepts user files or arbitrary paths. */
    private fun runCrashProof(requestedStep: String?, recovering: Boolean) {
        button.isEnabled = false
        status.text = "Running generated-byte publication/restart test…"
        Thread {
            val steps = setOf("object_created", "object_chunk", "object_synced", "object_closed",
                "object_directory_synced", "head_synced", "head_renamed", "head_directory_synced")
            val oldId = "00000000000000000000000000000001"
            val newId = "00000000000000000000000000000002"
            val oldBytes = byteArrayOf(1, 2, 3)
            val newBytes = ByteArray(128 * 1024) { (it % 251).toByte() }
            val magic = "DocSafe generated publication fixture v1\n"
            var result: String
            try {
                val root = noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-publication-crash-fixture")
                if (!recovering) {
                    check(requestedStep in steps)
                    Files.createDirectory(root) // Existing evidence must never be overwritten.
                    java.io.FileOutputStream(root.resolve("fixture.config").toFile()).use {
                        it.write((magic + requestedStep).toByteArray(Charsets.US_ASCII)); it.fd.sync()
                    }
                    StorageProofIo.sync(root)
                    StorageProofIo.acquire(root).use { lease ->
                        lease.publish(oldId, ByteArrayInputStream(oldBytes), null, oldId.toByteArray(), {}, {})
                        lease.publish(newId, ByteArrayInputStream(newBytes), oldId.toByteArray(), newId.toByteArray(), {}, { step ->
                            if (step == requestedStep) {
                                android.util.Log.i("DocSafeStorageProof", "READY: $step")
                                runOnUiThread { if (!isDestroyed) status.text = "READY: $step — waiting for controlled process stop." }
                                CountDownLatch(1).await() // Host explicitly force-stops this synthetic process.
                            }
                        })
                    }
                    error("Requested crash boundary was not reached")
                } else {
                    check(Files.size(root.resolve("fixture.config")) <= 128)
                    val config = String(Files.readAllBytes(root.resolve("fixture.config")), Charsets.US_ASCII)
                    check(config.startsWith(magic))
                    val step = config.removePrefix(magic)
                    check(step in steps)
                    val committed = step == "head_renamed" || step == "head_directory_synced"
                    val expectedId = if (committed) newId else oldId
                    StorageProofIo.acquire(root).use { lease ->
                        fun verify() {
                            check(String(lease.readHead()) == expectedId)
                            lease.readObject(expectedId).use {
                                check(it.readBytes().contentEquals(if (committed) newBytes else oldBytes))
                            }
                        }
                        verify()
                        lease.recoverTemporary { verify() }
                        check(lease.recoverTemporary { verify() } == 0)
                        lease.readObject(oldId).use { check(it.readBytes().contentEquals(oldBytes)) }
                    }
                    // Cleanup only the exact owned, magic-checked synthetic namespace.
                    Files.newDirectoryStream(root).use { entries ->
                        for (entry in entries) {
                            val name = entry.fileName.toString()
                            check(name == "fixture.config" || name == "coordinator.lock" || name == "head.enc" ||
                                name.matches(Regex("[0-9a-f]{32}\\.(enc|pending|stage)")))
                            check(Files.isRegularFile(entry, LinkOption.NOFOLLOW_LINKS))
                        }
                    }
                    Files.newDirectoryStream(root).use { entries -> for (entry in entries) Files.delete(entry) }
                    Files.delete(root)
                    result = "PASS: process-death recovery at $step; ${if (committed) "new" else "old"} complete state retained."
                }
            } catch (error: Exception) {
                android.util.Log.e("DocSafeStorageProof", "Synthetic crash probe failed", error)
                result = "INCONCLUSIVE: crash proof ${error.javaClass.simpleName}; synthetic evidence retained."
            }
            android.util.Log.i("DocSafeStorageProof", result)
            runOnUiThread { if (!isFinishing && !isDestroyed) { status.text = result; button.isEnabled = true } }
        }.start()
    }
    override fun onDestroy() {
        if (bound) unbindService(connection)
        super.onDestroy()
    }
}
