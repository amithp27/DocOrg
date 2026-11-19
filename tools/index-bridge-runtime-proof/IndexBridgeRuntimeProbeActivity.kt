package dev.docorg.docorg

import android.app.Activity
import android.app.ActivityManager
import android.content.*
import android.os.*
import android.util.Log
import android.widget.TextView
import dev.docorg.docorg.index.IndexWire
import io.flutter.plugin.common.*
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.SecureRandom
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** TEST ONLY: actual Flutter Java codec/bridge/Binder/JNI; synthetic authorization.
 * No Flutter engine, Dart, Keystore, wallet, document input or hardware claim. */
class IndexBridgeRuntimeProbeActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var stopped = false
    @Volatile private var allowed = true
    @Volatile private var generation = 1L
    private var nonce = ""
    private var secret: ByteArray? = null
    private val result = JSONObject()
    private var phase = "entry"
    private var bridge: ExperimentalIndexBridge? = null
    private lateinit var messenger: LocalBinaryMessenger
    private lateinit var observed: ObservedContext
    private var handle: String? = null
    private var joinedCloses = 0
    private var keyTransfersWiped = 0
    private var claims = 0
    private var rejected = 0
    private var batches = 0
    private var maxBatchBytes = 0
    private val enrollment = "1".repeat(32)
    private val store = ByteArray(16) { 2 }
    private val cookie = ByteArray(160) { (it % 251 + 1).toByte() }
    private data class Row(val id: String, val time: Long, val payload: String)
    private data class Page(val rows: List<Row>, val more: Boolean)
    private val fixture = (0 until 10000).map { i ->
        Row("doc%05d".format(java.util.Locale.ROOT, i), 1451606400000000L + (i / 3) * 94608000000L, "fixture-payload-$i")
    }
    private val oracle by lazy { fixture.sortedWith(compareByDescending<Row> { it.time }.thenByDescending { it.id }) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val extras = intent.extras
        val value = extras?.get("run_nonce")
        if (savedInstanceState != null || intent.data != null || intent.clipData != null ||
            value !is String || !value.matches(Regex("[0-9a-f]{32}")) || extras.keySet() != setOf("run_nonce")) {
            finish(); return
        }
        nonce = value
        setContentView(TextView(this).apply { text = "Generated bridge runtime fixture\nSynthetic authorization only" })
        // Driver owns the hard deadline and process lifetime. This local control
        // invalidates authorization; it never reports an unjoined owner as PASS.
        main.postDelayed({ stopped = true; allowed = false }, 240000)
        Thread({
            try { exercise(); report("PASS_INDEX_BRIDGE_RUNTIME_COMPONENT_ONLY") }
            catch (failure: Throwable) {
                result.put("failure_type", failure.javaClass.simpleName).put("failure_phase", phase)
                try { destroyJoined() } catch (_: Throwable) { result.put("cleanup_unknown", true) }
                report("FAIL")
            } finally { secret?.fill(0); secret = null; cookie.fill(0) }
        }, "generated-bridge-fixture").start()
    }
    private fun progress(name: String) {
        phase = name
        Log.i("DocSafeIndexBridgeProgress", JSONObject().put("run_nonce", nonce).put("phase", name).toString())
    }
    private fun report(status: String) {
        if (status == "PASS_INDEX_BRIDGE_RUNTIME_COMPONENT_ONLY") onMain { main.removeCallbacksAndMessages(null) }
        secret?.fill(0); secret = null; cookie.fill(0)
        result.put("status", status).put("run_nonce", nonce).put("phase", phase)
            .put("documents", 10000).put("members", 1).put("trips", 1)
            .put("joined_closes", joinedCloses).put("key_transfers_wiped", keyTransfersWiped)
            .put("claims", claims).put("rejected_calls", rejected)
            .put("batch_count", batches).put("max_batch_bytes", maxBatchBytes)
            .put("authorization", "SYNTHETIC_GENERATION_ONLY").put("root_auth", "NOT_RUN")
            .put("dart_engine", "NOT_RUN").put("app_ui", "NOT_RUN").put("physical_device", "NOT_RUN")
        Log.i("DocSafeIndexBridgeResult", result.toString())
    }
    private fun <T> onMain(action: () -> T): T {
        check(Looper.myLooper() != Looper.getMainLooper())
        val gate = CountDownLatch(1)
        var value: T? = null; var failure: Throwable? = null
        main.post { try { value = action() } catch (error: Throwable) { failure = error } finally { gate.countDown() } }
        check(gate.await(10, TimeUnit.SECONDS)) { "Main control deadline" }
        failure?.let { throw it }
        @Suppress("UNCHECKED_CAST") return value as T
    }
    private fun freshBridge() {
        check(bridge == null)
        onMain {
            observed = ObservedContext(applicationContext)
            messenger = LocalBinaryMessenger()
            bridge = ExperimentalIndexBridge(observed, MethodChannel(messenger, "docsafe.experimental.index", messenger.codec),
                { locator, selected ->
                    check(!stopped && allowed && locator == enrollment && selected.contentEquals(store))
                    generation
                }, { locator, selected, expected ->
                    !stopped && allowed && expected == generation && locator == enrollment && selected.contentEquals(store)
                })
        }
    }
    private fun destroyJoined() {
        val gate = CountDownLatch(1)
        var failure: Exception? = null
        onMain {
            val old = bridge
            if (old == null) gate.countDown()
            else old.destroy { error ->
                failure = error
                if (error == null) bridge = null
                gate.countDown()
            }
        }
        check(gate.await(10, TimeUnit.SECONDS)) { "Bridge destroy deadline" }
        failure?.let { throw it }
    }
    private fun request(method: String, arguments: Map<String, Any?> = emptyMap()): WireReply {
        check(!stopped) { "Probe revoked" }
        return messenger.request(method, arguments)
    }
    private fun claim(): String {
        val reply = request("claimHandle", mapOf("enrollment" to enrollment, "store" to store))
        check(reply.error == null && reply.value is String)
        val token = reply.value as String
        check(token.matches(Regex("[0-9a-f]{32}")) && token != "0".repeat(32))
        claims++; return token
    }
    private fun open(token: String, shouldSucceed: Boolean = true) {
        val key = checkNotNull(secret).copyOf()
        val reply = try { request("open", mapOf("handle" to token, "enrollment" to enrollment, "store" to store, "key" to key)) }
            finally { key.fill(0) }
        // ObservedCodec delegates decoding to the actual StandardMethodCodec;
        // this reference is the bridge's decoded mutable transfer, not input.
        check(onMain { messenger.codec.takeWipedKey() }); keyTransfersWiped++
        if (shouldSucceed) {
            check(reply.error == null && reply.value == null)
            handle = token
        } else { check(reply.error != null); rejected++ }
    }
    private fun closeJoined() {
        val token = checkNotNull(handle)
        val reply = request("close", mapOf("handle" to token))
        check(reply.error == null && reply.value == null)
        check(onMain { observed.joinedAfterEndpoint() }) { "Close ACK without observed endpoint death/local unbind" }
        handle = null; joinedCloses++
    }
    private fun <T> command(code: Int, first: ByteArray? = null, second: ByteArray? = null,
        counts: LongArray? = null, consume: (Int, ByteArray?) -> T): T {
        val reply = request("command", mapOf("handle" to checkNotNull(handle), "code" to code,
            "first" to first, "second" to second, "kind" to 0, "counts" to counts))
        check(reply.error == null)
        val map = reply.value as? Map<*, *> ?: error("Command envelope")
        check(map.keys == setOf("status", "bytes"))
        val bytes = map["bytes"] as? ByteArray
        try { return consume(map["status"] as Int, bytes) } finally { bytes?.fill(0) }
    }
    private fun ok(code: Int, first: ByteArray? = null, counts: LongArray? = null) {
        command(code, first, counts = counts) { status, bytes -> check(status == IndexWire.OK && bytes == null) }
    }
    private class Packet(op: Int) {
        val out = ByteArrayOutputStream()
        init { out.write(byteArrayOf(68,83,73,88,1,op.toByte(),0,0)) }
        fun number(n: Long, size: Int): Packet { repeat(size) { out.write((n ushr (it * 8)).toInt() and 255) }; return this }
        fun bytes(b: ByteArray): Packet { out.write(b); return this }
        fun text(s: String): Packet { val b = s.toByteArray(Charsets.UTF_8); return number(b.size.toLong(),2).bytes(b) }
        fun finish() = out.toByteArray()
    }
    private fun record(p: Packet, kind: Int, id: String, time: Long, payload: String, label: String) {
        val b = payload.toByteArray(Charsets.UTF_8)
        p.number(kind.toLong(),1).text(id).number(time,8).text(if (kind == 0) "custom" else "")
            .number(b.size.toLong(),4).bytes(b).number(1,2).text(label).number(if (kind == 0) 2 else 0,2)
        if (kind == 0) p.number(1,1).text("member").number(2,1).text("trip")
    }
    private fun put(packet: ByteArray) {
        check(packet.size <= 524288); maxBatchBytes = maxOf(maxBatchBytes,packet.size); batches++
        try { ok(IndexWire.PUT, packet); ok(IndexWire.FLUSH) } finally { packet.fill(0) }
    }
    private fun query(cursor: Row? = null, text: String = "", person: String = "", trip: String = ""): ByteArray =
        Packet(2).number(0,1).number(1,1).number(if (cursor == null) 0 else 1,1).number(0,1)
            .number(50,2).number(2000,2).number(-1,8).number(-1,8).number(cursor?.time ?: 0,8)
            .text(text).text(person).text(trip).text("").text(cursor?.id ?: "").finish()
    private fun parse(borrowed: ByteArray?): Page {
        val b = ByteBuffer.wrap(checkNotNull(borrowed)).order(ByteOrder.LITTLE_ENDIAN)
        check(b.remaining() >= 12)
        check(ByteArray(6).also { b.get(it) }.contentEquals(byteArrayOf(68,83,73,82,1,2)))
        check(b.get().toInt() == 0); val more = b.get().toInt(); check(more in 0..1)
        val count = b.int; check(count in 0..50)
        val rows = ArrayList<Row>(count)
        repeat(count) {
            val n = b.short.toInt() and 65535; check(n in 1..128 && b.remaining() >= n + 12)
            val id = ByteArray(n).also { b.get(it) }.toString(Charsets.UTF_8)
            val time = b.long; val size = b.int; check(size in 1..12288 && size <= b.remaining())
            val payload = ByteArray(size).also { b.get(it) }.toString(Charsets.UTF_8)
            rows.add(Row(id,time,payload))
        }
        check(!b.hasRemaining()); return Page(rows,more == 1)
    }
    private fun page(cursor: Row? = null, text: String = "", person: String = "", trip: String = ""): Page {
        val wire = query(cursor,text,person,trip)
        try { return command(IndexWire.QUERY, cookie, wire) { status, bytes -> check(status == 0); parse(bytes) } }
        finally { wire.fill(0) }
    }
    private fun completePagination(measure: Boolean) {
        var cursor: Row? = null; var count = 0; var pages = 0
        do {
            val next = page(cursor)
            check(next.rows.isNotEmpty())
            next.rows.forEach { row -> check(count < oracle.size && row == oracle[count]) { "row $count observed=$row expected=${oracle.getOrNull(count)}" }; count++ }
            pages++; check(pages <= 200)
            cursor = next.rows.last()
            check(next.more == (count < oracle.size)) { "more=${next.more} verified=$count" }
        } while (next.more)
        check(count == 10000 && pages == 200)
        result.put(if (measure) "initial_rows_verified" else "reopened_rows_verified",count)
            .put(if (measure) "initial_pages" else "reopened_pages",pages)
    }
    private fun noWorkerOnClaims() {
        check(onMain { observed.binds == 0 && observed.endpoint == null })
        val manager = getSystemService(ACTIVITY_SERVICE) as ActivityManager
        val processes = manager.runningAppProcesses.orEmpty()
        check(processes.any { it.processName == packageName }) // Positive control.
        check(processes.none { it.processName == packageName + ":index" })
        result.put("claim_only_no_worker", true)
    }
    private fun exercise() {
        secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
        freshBridge()
        progress("claim_boundaries")
        open("0".repeat(31) + "1", false)
        val older = claim(); val selected = claim()
        open(older, false)
        noWorkerOnClaims()
        open(selected)
        progress("build_10000")
        ok(IndexWire.BEGIN, cookie)
        val people = Packet(1).number(2,4)
        record(people,1,"member",0,"generated-member","Generated member")
        record(people,2,"trip",0,"generated-trip","Generated trip")
        put(people.finish())
        fixture.chunked(128).forEachIndexed { index, rows ->
            val batch = Packet(1).number(rows.size.toLong(),4)
            rows.forEach { record(batch,0,it.id,it.time,it.payload,"generated ${it.id}") }
            put(batch.finish())
            if (index % 10 == 0) progress("build_batch_$index")
        }
        ok(IndexWire.FINISH,counts=longArrayOf(10000,1,1)); ok(IndexWire.ADMIT,cookie)
        completePagination(true)
        closeJoined()
        open(selected, false) // consumed handle cannot reopen after exact close
        result.put("consumed_refused",true).put("unclaimed_refused",true).put("older_issued_refused",true)
        destroyJoined()

        progress("fresh_bridge_reopen")
        freshBridge()
        val reopened = claim()
        check(reopened != selected && reopened.take(16) == selected.take(16))
        open(reopened)
        val staleClose = request("close", mapOf("handle" to selected))
        check(staleClose.error == null && onMain { observed.endpoint?.isBinderAlive == true })
        check(page().rows == oracle.take(50))
        result.put("stale_close_preserved_fresh_worker",true)
        val wrong = cookie.copyOf().also { it[0] = (it[0].toInt() xor 1).toByte() }
        val q = query()
        try { command(IndexWire.QUERY,wrong,q) { status, bytes -> check(status == IndexWire.MISMATCH && bytes == null) } }
        finally { wrong.fill(0); q.fill(0) }
        result.put("wrong_cookie_no_rows",true)
        completePagination(false)
        generation++
        val revoked = request("command", mapOf("handle" to reopened, "code" to IndexWire.ADMIT, "kind" to 0, "first" to cookie))
        check(revoked.error != null); rejected++
        result.put("active_generation_revoked",true)
        closeJoined(); destroyJoined()

        progress("claim_generation_and_authority_fences")
        freshBridge()
        val beforeGeneration = claim()
        generation++ // authorize still returns success with a different generation.
        open(beforeGeneration,false)
        check(onMain { observed.binds == 0 })
        result.put("claim_generation_changed_refused",true)
        val beforeRevocation = claim()
        allowed = false
        open(beforeRevocation,false)
        check(onMain { observed.binds == 0 })
        allowed = true
        result.put("claim_authorization_revoked_refused",true)
        val finalHandle = claim()
        open(finalHandle)
        check(page().rows == oracle.take(50))
        closeJoined(); destroyJoined()
        result.put("fresh_bridge_cycles",3).put("final_owner_joined",true)
        progress("complete")
    }
    override fun onDestroy() {
        stopped = true; allowed = false
        secret?.fill(0)
        bridge?.destroy { error -> if (error == null) bridge = null }
        super.onDestroy()
    }

    /** Wrap only Android binding observation; the real remote IBinder and
     * production ServiceConnection receive unchanged callbacks. */
    private class ObservedContext(base: Context) : ContextWrapper(base) {
        private val connections = mutableMapOf<ServiceConnection, ServiceConnection>()
        var binds = 0
        var endpoint: IBinder? = null
        override fun bindService(intent: Intent, connection: ServiceConnection, flags: Int): Boolean {
            check(Looper.myLooper() == Looper.getMainLooper())
            check(connections.isEmpty())
            binds++
            val observed = object: ServiceConnection {
                override fun onServiceConnected(name: ComponentName, service: IBinder) {
                    endpoint = service; connection.onServiceConnected(name, service)
                }
                override fun onServiceDisconnected(name: ComponentName) = connection.onServiceDisconnected(name)
                override fun onBindingDied(name: ComponentName) = connection.onBindingDied(name)
                override fun onNullBinding(name: ComponentName) = connection.onNullBinding(name)
            }
            connections[connection] = observed
            val admitted = super.bindService(intent, observed, flags)
            if (!admitted) connections.remove(connection)
            return admitted
        }
        override fun unbindService(connection: ServiceConnection) {
            val observed = connections[connection] ?: error("Missing exact generated binding")
            super.unbindService(observed)
            connections.remove(connection)
        }
        fun joinedAfterEndpoint() = endpoint != null && endpoint?.isBinderAlive == false && connections.isEmpty()
    }
    private data class WireReply(val value: Any?, val error: String?)

    /** A real MethodChannel registered handler, invoked through actual encoded
     * Flutter Java bytes on Android main. No fake MethodCall/Result classes. */
    private inner class LocalBinaryMessenger : BinaryMessenger {
        val codec = ObservedCodec()
        private var registered: BinaryMessenger.BinaryMessageHandler? = null
        override fun send(channel: String, message: ByteBuffer?) { error("No Dart endpoint") }
        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) { error("No Dart endpoint") }
        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            check(Looper.myLooper() == Looper.getMainLooper() && channel == "docsafe.experimental.index")
            registered = handler
        }
        fun request(method: String, arguments: Map<String, Any?>): WireReply {
            check(Looper.myLooper() != Looper.getMainLooper())
            val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
            val response = CountDownLatch(1); val returned = CountDownLatch(1)
            var reply: WireReply? = null
            main.post {
                try {
                    check(Looper.myLooper() == Looper.getMainLooper())
                    encoded.flip()
                    checkNotNull(registered).onMessage(encoded) { envelope ->
                        try {
                            if (envelope == null) reply = WireReply(null, "not_implemented")
                            else {
                                envelope.flip()
                                reply = WireReply(StandardMethodCodec.INSTANCE.decodeEnvelope(envelope), null)
                            }
                        } catch (error: FlutterException) { reply = WireReply(null, error.code) }
                        catch (_: Throwable) { reply = WireReply(null, "invalid_codec_reply") }
                        finally { response.countDown() }
                    }
                } catch (_: Throwable) { reply = WireReply(null, "dispatch_failed"); response.countDown() }
                finally {
                    // This buffer was created by this fixture. It is not a
                    // framework-owned incoming/returned ByteBuffer.
                    encoded.clear(); while (encoded.hasRemaining()) encoded.put(0.toByte())
                    returned.countDown()
                }
            }
            check(response.await(10, TimeUnit.SECONDS) && returned.await(10, TimeUnit.SECONDS)) { "Wire reply deadline" }
            return checkNotNull(reply)
        }
    }
    /** Delegates every byte to the actual SDK codec and observes only the exact
     * mutable decoded key reference passed into the production bridge. */
    private class ObservedCodec : MethodCodec {
        private val actual = StandardMethodCodec.INSTANCE
        private var decodedKey: ByteArray? = null
        override fun decodeMethodCall(message: ByteBuffer): MethodCall {
            val call = actual.decodeMethodCall(message)
            if (call.method == "open") {
                check(decodedKey == null)
                decodedKey = call.argument<ByteArray>("key")
            }
            return call
        }
        fun takeWipedKey(): Boolean {
            val key = decodedKey ?: return false
            decodedKey = null
            return key.size == 32 && key.all { it == 0.toByte() }
        }
        override fun encodeMethodCall(call: MethodCall): ByteBuffer = actual.encodeMethodCall(call)
        override fun encodeSuccessEnvelope(value: Any?): ByteBuffer = actual.encodeSuccessEnvelope(value)
        override fun encodeErrorEnvelope(code: String, message: String?, details: Any?): ByteBuffer = actual.encodeErrorEnvelope(code,message,details)
        override fun encodeErrorEnvelopeWithStacktrace(code: String, message: String?, details: Any?, stacktrace: String?): ByteBuffer =
            actual.encodeErrorEnvelopeWithStacktrace(code,message,details,stacktrace)
        override fun decodeEnvelope(envelope: ByteBuffer): Any? = actual.decodeEnvelope(envelope)
    }
}
