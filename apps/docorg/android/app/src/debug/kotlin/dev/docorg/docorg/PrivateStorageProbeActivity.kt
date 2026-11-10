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

/** Debug-only synthetic I/O probe. It is not an encrypted wallet adapter. */
class PrivateStorageProbeActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var button: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply {
            textSize = 16f
            text = "Synthetic private storage test. No documents or keys are used."
        }
        button = Button(this).apply {
            text = "Start storage test"
            setOnClickListener { runProbe() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 32, 32, 32)
            addView(status)
            addView(button)
        })
    }

    private fun runProbe() {
        button.isEnabled = false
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
                    repeat(64) {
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
                check(file.length() == 4L * 1024 * 1024)
                check(MessageDigest.isEqual(expected.digest(), actual.digest()))
                passed = true
            } catch (error: Exception) {
                failure = error.javaClass.simpleName
            } finally {
                val cleaned = file == null || !file.exists() || file.delete()
                val result = when {
                    !cleaned -> "INCONCLUSIVE: synthetic file cleanup failed."
                    passed -> "PASS: synthetic 4 MiB private-file write, sync, read and cleanup."
                    else -> "INCONCLUSIVE: storage test failed ($failure)."
                }
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) {
                        status.text = result
                        button.isEnabled = true
                    }
                }
            }
        }.start()
    }
}
