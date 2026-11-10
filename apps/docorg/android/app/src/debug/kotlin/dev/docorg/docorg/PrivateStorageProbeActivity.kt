package dev.docorg.docorg

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.CountDownLatch

/** Debug-only synthetic I/O probe. It is not an encrypted wallet adapter. */
class PrivateStorageProbeActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var button: Button
    private lateinit var largeButton: Button
    private lateinit var prepareButton: Button
    private lateinit var checkButton: Button
    private lateinit var partialButton: Button
    private lateinit var checkPartialButton: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply {
            textSize = 16f
            text = "Synthetic private storage test. No documents or keys are used."
        }
        button = Button(this).apply {
            text = "Start 4 MiB test"
            setOnClickListener { runProbe(4) }
        }
        largeButton = Button(this).apply {
            text = "Start 100 MiB test"
            setOnClickListener { runProbe(100) }
        }
        prepareButton = Button(this).apply {
            text = "Prepare restart test"
            setOnClickListener { prepareRestartTest() }
        }
        checkButton = Button(this).apply {
            text = "Check restart test"
            setOnClickListener { checkRestartTest() }
        }
        partialButton = Button(this).apply {
            text = "Prepare interrupted write"
            setOnClickListener { prepareInterruptedWrite() }
        }
        checkPartialButton = Button(this).apply {
            text = "Check interrupted write"
            setOnClickListener { checkInterruptedWrite() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 32, 32, 32)
            addView(status)
            addView(button)
            addView(largeButton)
            addView(prepareButton)
            addView(checkButton)
            addView(partialButton)
            addView(checkPartialButton)
        })
    }

    private fun runProbe(mebibytes: Int) {
        button.isEnabled = false
        largeButton.isEnabled = false
        prepareButton.isEnabled = false
        checkButton.isEnabled = false
        partialButton.isEnabled = false
        checkPartialButton.isEnabled = false
        status.text = "Running synthetic private storage test…"
        Thread {
            var file: File? = null
            var passed = false
            var failure = "unknown"
            try {
                val parent = noBackupFilesDir.canonicalFile
                file = File.createTempFile("docsafe-proof-", ".tmp", parent)
                check(file.canonicalFile.parentFile == parent)
                val expected = MessageDigest.getInstance("SHA-256")
                val chunk = ByteArray(64 * 1024) { (it % 251).toByte() }
                FileOutputStream(file).use { output ->
                    repeat(mebibytes * 16) {
                        output.write(chunk)
                        expected.update(chunk)
                    }
                    output.flush()
                    output.fd.sync()
                }
                val actual = MessageDigest.getInstance("SHA-256")
                FileInputStream(file).use { input ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        actual.update(buffer, 0, count)
                    }
                }
                check(file.length() == mebibytes.toLong() * 1024 * 1024)
                check(MessageDigest.isEqual(expected.digest(), actual.digest()))
                passed = true
            } catch (error: Exception) {
                failure = error.javaClass.simpleName
            } finally {
                val cleaned = file == null || !file.exists() || file.delete()
                val result = when {
                    !cleaned -> "INCONCLUSIVE: synthetic file cleanup failed."
                    passed -> "PASS: synthetic $mebibytes MiB private-file write, sync, read and cleanup."
                    else -> "INCONCLUSIVE: storage test failed ($failure)."
                }
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) {
                        status.text = result
                        button.isEnabled = true
                        largeButton.isEnabled = true
                        prepareButton.isEnabled = true
                        checkButton.isEnabled = true
                        partialButton.isEnabled = true
                        checkPartialButton.isEnabled = true
                    }
                }
            }
        }.start()
    }

    // This marker contains only public synthetic bytes. It deliberately remains
    // on disk across a forced process stop and is never used by the wallet.
    private fun restartFile() = File(noBackupFilesDir, "docsafe-synthetic-restart.tmp")

    private fun prepareRestartTest() {
        try {
            val file = restartFile()
            check(file.createNewFile()) { "Previous synthetic marker exists" }
            FileOutputStream(file).use { output ->
                output.write("DocSafe synthetic restart marker".toByteArray(Charsets.UTF_8))
                output.fd.sync()
            }
            status.text = "READY: synthetic marker staged. The computer can now stop and restart the test."
        } catch (error: Exception) {
            status.text = "INCONCLUSIVE: could not stage marker (${error.javaClass.simpleName})."
        }
    }

    private fun checkRestartTest() {
        val file = restartFile()
        try {
            val expected = "DocSafe synthetic restart marker".toByteArray(Charsets.UTF_8)
            check(file.length() == expected.size.toLong())
            check(file.readBytes().contentEquals(expected))
            check(file.delete())
            status.text = "PASS: synthetic staged marker survived restart and was removed."
        } catch (error: Exception) {
            status.text = "INCONCLUSIVE: restart check failed (${error.javaClass.simpleName}); synthetic marker may remain."
        }
    }

    private fun partialFile() = File(noBackupFilesDir, "docsafe-synthetic-partial.tmp")

    private fun prepareInterruptedWrite() {
        partialButton.isEnabled = false
        Thread {
            try {
                val file = partialFile()
                check(file.createNewFile()) { "Previous synthetic partial file exists" }
                FileOutputStream(file).use { output ->
                    output.write(ByteArray(64 * 1024) { (it % 251).toByte() })
                    output.flush()
                    output.fd.sync()
                    runOnUiThread {
                        if (!isFinishing && !isDestroyed) {
                            status.text = "READY: partial synthetic write is in progress. The computer can stop the test."
                        }
                    }
                    // The test harness force-stops the process here. This intentionally
                    // leaves a partial public-data file for the next process to inspect.
                    CountDownLatch(1).await()
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) {
                        status.text = "INCONCLUSIVE: interrupted-write setup failed (${error.javaClass.simpleName})."
                        partialButton.isEnabled = true
                    }
                }
            }
        }.start()
    }

    private fun checkInterruptedWrite() {
        val file = partialFile()
        try {
            check(file.length() == 64L * 1024)
            check(file.readBytes().contentEquals(ByteArray(64 * 1024) { (it % 251).toByte() }))
            check(file.delete())
            status.text = "PASS: incomplete synthetic file detected and removed after process stop."
        } catch (error: Exception) {
            status.text = "INCONCLUSIVE: partial-file check failed (${error.javaClass.simpleName}); synthetic file may remain."
        }
    }
}
