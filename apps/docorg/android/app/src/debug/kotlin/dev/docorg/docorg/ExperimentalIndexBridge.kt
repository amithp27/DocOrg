package dev.docorg.docorg

import android.content.Context
import android.os.Looper
import dev.docorg.docorg.index.IndexWire
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.SecureRandom

/** Disposable metadata only. Native enrollment authority gates every transfer;
 * the portable owner must authenticate source/cookie and projection completion.
 * Never accepts paths, R0, original bytes or permission to publish a vault. */
internal class ExperimentalIndexBridge(
    private val context: Context,
    private val channel: MethodChannel,
    private val authorize: (String, ByteArray) -> Long,
    private val accepts: (String, ByteArray, Long) -> Boolean,
) {
    companion object {
        // Main-thread registry survives Activity replacement until exact join.
        private val active = mutableMapOf<String, ExperimentalIndexBridge>()
        // Constant-memory process identity. Issuance never resets on Activity
        // replacement/close, and old claims become invalid after a newer claim.
        private val processPrefix = ByteArray(8).also { SecureRandom().nextBytes(it) }
            .joinToString("") { "%02x".format(it.toInt() and 255) }
        private const val MAX_HANDLE_COUNTER = 9007199254740991L
        private var issuedCounter = 0L
        private class Claim(val token: String, val issuer: Any, val enrollment: String,
            val store: ByteArray, val generation: Long)
        private var latestClaim: Claim? = null
        private var lastConsumed: String? = null
        private fun clearClaim() { latestClaim?.store?.fill(0); latestClaim = null }
    }
    // Opaque identity only: the process claim never retains an Activity/bridge.
    private val issuer = Any()
    private var owner: IndexWorkerOwner? = null
    private var handle: String? = null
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
            val token = call.argument<Any>("handle")
            if(token !is String || !token.matches(Regex("[0-9a-f]{32}"))) { failure(result); return }
            val exact = active[token]
            if(exact == null) result.success(null) // No resource was admitted for this exact handle.
            else exact.revokeAll { error -> if(error == null) result.success(null) else failure(result, true) }
            return
        }
        if(call.method == "claimHandle") {
            try {
                check(!destroyed && owner == null && !closing && active.isEmpty())
                val locator = call.argument<String>("enrollment") ?: error("Missing enrollment")
                require(locator.matches(Regex("[0-9a-f]{32}")))
                val selected = call.argument<ByteArray>("store")?.copyOf() ?: error("Missing store")
                try {
                    require(selected.size == 16 && selected.any { it != 0.toByte() })
                    val current = authorize(locator, selected) // No worker/file/key IO.
                    check(issuedCounter < MAX_HANDLE_COUNTER) { "Index handles exhausted" }
                    val issued = processPrefix + (++issuedCounter).toString(16).padStart(16, '0')
                    clearClaim()
                    latestClaim = Claim(issued, issuer, locator, selected.copyOf(), current)
                    result.success(issued)
                } finally { selected.fill(0) }
            } catch(_: Exception) { failure(result) }
            return
        }
        if(call.method == "open") {
            // Own/wipe the codec transfer even for rejected admission.
            val key = call.argument<Any>("key") as? ByteArray
            try {
                check(!destroyed && owner == null && !closing)
                val token = call.argument<String>("handle") ?: error("Missing index handle")
                require(token.matches(Regex("[0-9a-f]{32}")) && !token.matches(Regex("0{32}")))
                val claim = latestClaim
                check(active.isEmpty() && claim != null && token == claim.token && token != lastConsumed)
                lastConsumed = token // One use, including malformed/foreign/stale attempts.
                latestClaim = null
                try {
                    require(key != null && key.size == 32)
                    check(claim.issuer === issuer) { "Foreign claim issuer" }
                    val locator = call.argument<String>("enrollment") ?: error("Missing enrollment")
                    require(locator == claim.enrollment)
                    val selected = call.argument<ByteArray>("store")?.copyOf() ?: error("Missing store")
                    require(selected.size == 16 && selected.contentEquals(claim.store))
                    val current = authorize(locator, selected)
                    check(current == claim.generation) { "Claim authorization generation changed" }
                    enrollment = locator; store = selected; generation = current
                    val scope = locator + selected.joinToString("") { "%02x".format(it.toInt() and 255) }
                    val created = IndexWorkerOwner(context, current + 1, scope, ::checkCurrent)
                    owner = created // Before bind or any asynchronous/key transfer.
                    handle = token; active[token] = this
                    created.open(locator, key) { error ->
                        // A drained callback from a closed owner must never revoke
                        // a replacement admitted by the external close consumer.
                        if(owner !== created) { failure(result); return@open }
                        if(error == null) {
                            try { checkCurrent(); result.success(null) }
                            catch(_: Exception) { revokeAll { cleanup -> failure(result, cleanup != null) } }
                        } else revokeAll { cleanup -> failure(result, cleanup != null) }
                    }
                } finally { claim.store.fill(0) }
            } catch(_: Exception) { failure(result, owner != null) }
            finally { key?.fill(0) }
            return
        }
        if(call.method != "command") { result.notImplemented(); return }
        try {
            check(call.argument<String>("handle") == handle && handle != null)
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
        if(latestClaim?.issuer === issuer) clearClaim()
        closing = true
        val previous = owner
        if(previous == null) { closing = false; complete(null); return }
        previous.close { error ->
            if(error == null && owner === previous) {
                handle?.let { if(active[it] === this) active.remove(it) }; handle = null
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
