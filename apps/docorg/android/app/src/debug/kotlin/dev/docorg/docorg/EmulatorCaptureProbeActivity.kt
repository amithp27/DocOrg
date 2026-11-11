package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.view.WindowManager
import android.widget.TextView
import dev.docorg.docorg.source.ExperimentalCapturedInput
import dev.docorg.docorg.source.ExperimentalSourceLength
import java.util.concurrent.Executors

/** Emulator-only component proof. Uses the real in-memory capture Activity;
 * owns no wallet, root key, arbitrary input path or production admission flag.
 * The harness must additionally pin the exact owned AVD before launching it.
 */
class EmulatorCaptureProbeActivity : Activity() {
    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var status: TextView
    private var ticket: String? = null
    private var destroyed = false
    private var resultReceived = false
    private var failedInput: ParcelFileDescriptor? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        status = TextView(this).apply {
            text = "Virtual camera component test; no wallet or user documents."
            textSize = 19f
            setPadding(32, 48, 32, 32)
        }
        setContentView(status)
        // This is a restriction on a debug test, never evidence of key security.
        val emulator = try {
            Class.forName("android.os.SystemProperties")
                .getMethod("get", String::class.java)
                .invoke(null, "ro.kernel.qemu") == "1"
        } catch (_: Exception) { false }
        if (!emulator || state != null) { finish(); return }
        try {
            ticket = ExperimentalCaptureActivity.reserve()
            startActivityForResult(Intent(this, ExperimentalCaptureActivity::class.java)
                .putExtra("docsafe.capture.ticket", ticket), 0x5D41)
            android.util.Log.i("DocSafeCameraProbe", "STAGE_CAMERA_LAUNCHED")
        } catch (error: Exception) {
            finishResult("FAIL_CAMERA_LAUNCH_${error.javaClass.simpleName}")
        }
    }

    @Deprecated("Debug component uses the same legacy result boundary as the source adapter")
    override fun onActivityResult(request: Int, code: Int, data: Intent?) {
        super.onActivityResult(request, code, data)
        if (request != 0x5D41 || resultReceived) return
        resultReceived = true
        android.util.Log.i("DocSafeCameraProbe", "STAGE_CAMERA_RESULT ok=${code == RESULT_OK}")
        val ownedTicket = ticket
        if (ownedTicket == null) { finishResult("FAIL_CAMERA_NO_TICKET"); return }
        // Joined cancellation proves camera callback/temporary owners have
        // settled before the result can be consumed by another operation.
        fun afterJoin(input: ParcelFileDescriptor?, cleanup: Exception?) {
            if (cleanup != null) {
                finishResult("FAIL_CAMERA_CLEANUP_${cleanup.javaClass.simpleName}")
            } else {
                ticket = null
                failedInput = input
                android.util.Log.i("DocSafeCameraProbe", "STAGE_CAMERA_JOINED")
                worker.execute {
                    var outcome = "FAIL_CAMERA_RESULT"
                    try {
                        check(!destroyed)
                        if (code != RESULT_OK) {
                            check(input == null)
                            outcome = "PASS_CAMERA_CANCELLED descriptor=false"
                        } else {
                            check(input != null)
                            val size = data!!.getLongExtra("docsafe.capture.bytes", -1)
                            check(size in 1..16L * 1024 * 1024 && size == input.statSize)
                            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                            ExperimentalCapturedInput.open(input).use { descriptor ->
                                BitmapFactory.decodeFileDescriptor(descriptor.fileDescriptor, null, bounds)
                            }
                            check(bounds.outMimeType == "image/jpeg")
                            check(bounds.outWidth in 480..4096 && bounds.outHeight in 480..4096)
                            check(bounds.outWidth.toLong() * bounds.outHeight <= 12_582_912)
                            val length = ExperimentalSourceLength(16L * 1024 * 1024, size)
                            val bytes = ByteArray(65536)
                            try {
                                ExperimentalCapturedInput.open(input).createInputStream().use { stream ->
                                    while (true) {
                                        val count = stream.read(bytes)
                                        if (count < 0) break
                                        length.accept(count)
                                    }
                                    length.finish()
                                }
                            } finally { bytes.fill(0) }
                            outcome = "PASS_CAMERA_CAPTURE bytes=$size width=${bounds.outWidth} height=${bounds.outHeight} sealed=true"
                        }
                    } catch (error: Exception) {
                        outcome = "FAIL_CAMERA_RESULT_${error.javaClass.simpleName}"
                    } finally {
                        try { input?.close(); failedInput = null }
                        catch (error: Exception) { outcome = "FAIL_CAMERA_CLOSE_${error.javaClass.simpleName}" }
                    }
                    runOnUiThread { finishResult(outcome) }
                }
            }
        }
        if (code == RESULT_OK && data?.getStringExtra("docsafe.capture.ticket") == ownedTicket) {
            ExperimentalCaptureActivity.claimPending(ownedTicket,
                data.getLongExtra("docsafe.capture.bytes", -1), { !destroyed }, ::afterJoin)
        } else ExperimentalCaptureActivity.cancelPending(ownedTicket) { error ->
            afterJoin(null, error ?: if (code == RESULT_OK) java.io.IOException("Result ticket mismatch") else null)
        }
    }

    private fun finishResult(value: String) {
        android.util.Log.i("DocSafeCameraProbe", value)
        if (!destroyed) status.text = value
    }

    override fun onDestroy() {
        destroyed = true
        // Never release the camera reservation before joining its callback.
        val ownedTicket = ticket
        fun releaseInputAndWorker() {
            worker.execute {
                try { failedInput?.close(); failedInput = null }
                catch (_: Exception) { android.util.Log.i("DocSafeCameraProbe", "FAIL_CAMERA_DESTROY_INPUT_CLOSE") }
            }
            worker.shutdown()
        }
        if (ownedTicket != null) ExperimentalCaptureActivity.cancelPending(ownedTicket) { error ->
            if (error != null) android.util.Log.i("DocSafeCameraProbe", "FAIL_CAMERA_DESTROY_CLEANUP")
            else releaseInputAndWorker()
        } else releaseInputAndWorker()
        super.onDestroy()
    }
}
