package dev.docorg.docorg

import android.content.Context
import android.os.Looper
import dev.docorg.docorg.index.IndexWire
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Disposable metadata only. Native enrollment authority gates every transfer;
 * the portable owner must authenticate source/cookie and projection completion.
 * Never accepts paths, R0, original bytes or permission to publish a vault. */
internal class ExperimentalIndexBridge(
    private val context: Context,
    private val channel: MethodChannel,
    private val authorize: (String, ByteArray) -> Long,
    private val accepts: (String, ByteArray, Long) -> Boolean,
) {
    private var owner: IndexWorkerOwner? = null
    private var destroyed = false
    private var closing = false
    private var enrollment: String? = null
    private var store: ByteArray? = null
    private var generation = -1L
    init { channel.setMethodCallHandler(::handle) }
    private fun checkCurrent() {
        check(!destroyed && !closing)
        check(accepts(enrollment ?: error("Index enrollment absent"),
            store ?: error("Index store absent"), generation)) { "Index enrollment revoked" }
    }
    private fun failure(result: MethodChannel.Result, cleanup: Boolean = false) {
        result.error(if(cleanup) "index_cleanup_pending" else "index_unavailable",
            if(cleanup) "Index cleanup remains owned" else "Disposable index unavailable", null)
    }
    private class Reply(private val delegate: MethodChannel.Result): MethodChannel.Result {
        private var delivered = false
        override fun success(value: Any?) { if(!delivered) { delivered = true; delegate.success(value) } }
        override fun error(code: String, message: String?, details: Any?) { if(!delivered) { delivered = true; delegate.error(code, message, details) } }
        override fun notImplemented() { if(!delivered) { delivered = true; delegate.notImplemented() } }
    }
    private fun handle(call: MethodCall, delegate: MethodChannel.Result) {
        val result = Reply(delegate)
        check(Looper.myLooper() == Looper.getMainLooper())
        if(call.method == "close") {
            revokeAll { error -> if(error == null) result.success(null) else failure(result, true) }
            return
        }
        if(call.method == "open") {
            // Own/wipe the codec transfer even for rejected admission.
            val key = call.argument<ByteArray>("key")
            try {
                check(!destroyed && owner == null && !closing)
                require(key != null && key.size == 32)
                val locator = call.argument<String>("enrollment") ?: error("Missing enrollment")
                require(locator.matches(Regex("[0-9a-f]{32}")))
                val selected = call.argument<ByteArray>("store")?.copyOf() ?: error("Missing store")
                require(selected.size == 16 && selected.any { it != 0.toByte() })
                val current = authorize(locator, selected)
                enrollment = locator; store = selected; generation = current
                val scope = locator + selected.joinToString("") { "%02x".format(it.toInt() and 255) }
                val created = IndexWorkerOwner(context, current + 1, scope, ::checkCurrent)
                owner = created // Before bind or any asynchronous/key transfer.
                created.open(locator, key) { error ->
                    // A drained callback from a closed owner must never revoke
                    // a replacement admitted by the external close consumer.
                    if(owner !== created) { failure(result); return@open }
                    if(error == null) {
                        try { checkCurrent(); result.success(null) }
                        catch(_: Exception) { revokeAll { cleanup -> failure(result, cleanup != null) } }
                    } else revokeAll { cleanup -> failure(result, cleanup != null) }
                }
            } catch(_: Exception) { failure(result, owner != null) }
            finally { key?.fill(0) }
            return
        }
        if(call.method != "command") { result.notImplemented(); return }
        try {
            checkCurrent()
            val code = call.argument<Int>("code") ?: error("Missing operation")
            require(code in IndexWire.BEGIN..IndexWire.QUERY)
            val first = call.argument<ByteArray>("first")
            val second = call.argument<ByteArray>("second")
            val kind = call.argument<Int>("kind") ?: 0
            val sizes = call.argument<LongArray>("counts")
            owner!!.command(code, first, second, kind, sizes) { status, bytes, error ->
                try {
                    checkCurrent()
                    if(error != null) failure(result)
                    else result.success(mapOf("status" to status, "bytes" to bytes?.copyOf()))
                    // Codec-owned result copies cannot be synchronously erased.
                } catch(_: Exception) { failure(result) }
            }
        } catch(_: Exception) { failure(result) }
    }
    /** Close revokes synchronously; exact worker/local join governs release.
     * On timeout retain the owner and allow an explicit close retry. */
    fun revokeAll(complete: (Exception?) -> Unit) {
        check(Looper.myLooper() == Looper.getMainLooper())
        closing = true
        val previous = owner
        if(previous == null) { closing = false; complete(null); return }
        previous.close { error ->
            if(error == null && owner === previous) {
                owner = null; enrollment = null; store?.fill(0); store = null; generation = -1
                closing = false
            }
            complete(error)
        }
    }
    fun destroy(complete: (Exception?) -> Unit) {
        destroyed = true; channel.setMethodCallHandler(null)
        revokeAll(complete)
    }
}
