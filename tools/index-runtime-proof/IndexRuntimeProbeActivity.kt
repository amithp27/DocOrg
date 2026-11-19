package dev.docorg.docorg

import android.app.Activity
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.WindowManager
import android.widget.TextView
import dev.docorg.docorg.index.IndexWire
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.SecureRandom
import kotlin.coroutines.*

/** Generated metadata only. Uses the production owner and real remote Service. */
class IndexRuntimeProbeActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private var owner: IndexWorkerOwner? = null
    private var secret: ByteArray? = null
    @Volatile private var terminal = false
    private var failing = false
    private var nonce = ""
    private val result = JSONObject()
    private val pageMs = mutableListOf<Double>()
    private var joinedCloses = 0
    private var batches = 0
    private var maxBatchBytes = 0
    private var keyTransfersWiped = 0
    private var phase = "entry"
    private data class Row(val id: String, val time: Long, val payload: String)
    private data class Page(val rows: List<Row>, val more: Boolean)
    private val fixture = (0 until 10000).map { i ->
        // Ten calendar years and deliberate equal timestamps; fixed oracle independent of reply order.
        Row("doc%05d".format(java.util.Locale.ROOT, i), 1451606400000000L + (i / 3) * 94608000000L, "fixture-payload-$i")
    }
    private val oracle by lazy { fixture.sortedWith(compareByDescending<Row> { it.time }.thenByDescending { it.id }) }
    private val cookie = ByteArray(160) { (it % 251 + 1).toByte() }
    private val cache = "7".repeat(32)
    private val scope = "8".repeat(64)
    private var generation = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // No arbitrary URI, path, action, or extra can enter this fixture.
        val extras = intent.extras
        val value = extras?.get("run_nonce")
        if (savedInstanceState != null || intent.data != null || intent.clipData != null ||
            value !is String || !value.matches(Regex("[0-9a-f]{32}")) || extras.keySet() != setOf("run_nonce")) {
            finish(); return
        }
        nonce = value
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(TextView(this).apply { text = "Generated metadata runtime proof\nNo document or wallet input" })
        main.postDelayed({ if (!terminal) fail(IllegalStateException("runtime deadline: $phase")) }, 240000)
        val work: suspend () -> Unit = { exercise() }
        work.startCoroutine(object : Continuation<Unit> {
            override val context = EmptyCoroutineContext
            override fun resumeWith(outcome: Result<Unit>) {
                outcome.fold({ finishResult("PASS_INDEX_RUNTIME_COMPONENT_ONLY") }, { fail(it) })
            }
        })
    }
    private fun progress(name: String) {
        phase = name
        Log.i("DocSafeIndexRuntimeProgress", JSONObject().put("run_nonce", nonce).put("phase", name).toString())
    }
    private fun finishResult(status: String) {
        if (terminal) return
        terminal = true
        secret?.fill(0); secret = null; cookie.fill(0)
        result.put("status", status).put("run_nonce", nonce).put("phase", phase)
            .put("documents", 10000).put("members", 1).put("trips", 1)
            .put("batch_count", batches).put("max_batch_bytes", maxBatchBytes)
            .put("joined_closes", joinedCloses).put("key_transfers_wiped", keyTransfersWiped)
            .put("root_auth", "NOT_RUN").put("app_ui", "NOT_RUN").put("client_death", "NOT_RUN")
            .put("direct_prereadmit_incomplete", "NOT_APPLICABLE_QUERY_AUTOADMITS")
            .put("measurement_scope", "single generated component run; not P24/P25, peak memory or app performance")
        Log.i("DocSafeIndexRuntimeResult", result.toString())
    }
    private fun fail(error: Throwable) {
        if (terminal || failing) return
        failing = true
        result.put("error_type", error.javaClass.simpleName).put("error_message",error.message?.take(240)).put("failure_phase", phase)
        val current = owner
        if (current == null) finishResult("FAIL")
        else current.close { cleanup ->
            if (cleanup == null) { owner = null; joinedCloses++ }
            result.put("failure_cleanup_joined", cleanup == null)
            finishResult("FAIL")
        }
    }
    private suspend fun open(key: ByteArray): Exception? = suspendCoroutine { done ->
        check(owner == null)
        val next = IndexWorkerOwner(applicationContext, ++generation, scope) { check(!terminal) }
        owner = next
        next.open(cache, key) { error ->
            check(key.all { it == 0.toByte() }); keyTransfersWiped++
            done.resume(error)
        }
    }
    private suspend fun closeJoined() = suspendCoroutine<Unit> { done ->
        val current = checkNotNull(owner)
        current.close { error ->
            if (error != null) done.resumeWithException(error)
            else { check(owner === current); owner = null; joinedCloses++; done.resume(Unit) }
        }
    }
    // Consumer executes before owner wipes the borrowed response, returns only decoded immutable values.
    private suspend fun <T> command(code: Int, first: ByteArray? = null, second: ByteArray? = null,
        counts: LongArray? = null, consume: (Int, ByteArray?) -> T): T = suspendCoroutine { done ->
        try {
            checkNotNull(owner).command(code, first, second, counts = counts) { status, borrowed, error ->
                if (error != null) done.resumeWithException(error)
                else try { done.resume(consume(status, borrowed)) } catch (failure: Throwable) { done.resumeWithException(failure) }
            }
        } catch (error: Throwable) { done.resumeWithException(error) }
    }
    private suspend fun ok(code: Int, first: ByteArray? = null, counts: LongArray? = null) {
        command(code, first, counts = counts) { status, bytes -> check(status == IndexWire.OK && bytes == null) { "command $code status $status" } }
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
    private suspend fun put(packet: ByteArray) {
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
    private suspend fun page(cursor: Row? = null, text: String = "", person: String = "", trip: String = ""): Page {
        val wire = query(cursor,text,person,trip)
        try { return command(IndexWire.QUERY, cookie, wire) { status, bytes -> check(status == 0); parse(bytes) } }
        finally { wire.fill(0) }
    }
    private suspend fun completePagination(measure: Boolean) {
        var cursor: Row? = null; var count = 0; var pages = 0
        do {
            val before = SystemClock.elapsedRealtimeNanos()
            val next = page(cursor)
            if (measure) {
                val elapsed = (SystemClock.elapsedRealtimeNanos() - before)/1e6
                pageMs.add(elapsed)
                Log.i("DocSafeIndexRuntimeSample", JSONObject().put("run_nonce",nonce)
                    .put("sample_index",pageMs.size-1).put("page_ms",elapsed).toString())
            }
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
    private suspend fun exercise() {
        secret = ByteArray(32).also { SecureRandom().nextBytes(it) }
        progress("cold_open")
        var start = SystemClock.elapsedRealtimeNanos()
        check(open(checkNotNull(secret).copyOf()) == null)
        result.put("cold_open_ms",(SystemClock.elapsedRealtimeNanos()-start)/1e6).put("cold_open_samples",1)
        progress("build_10000")
        start = SystemClock.elapsedRealtimeNanos()
        ok(IndexWire.BEGIN,cookie)
        val people = Packet(1).number(2,4)
        record(people,1,"member",0,"generated-member","member മലയാളം اردو")
        record(people,2,"trip",0,"generated-trip","journey 🧳")
        put(people.finish())
        fixture.chunked(128).forEachIndexed { index, rows ->
            val batch = Packet(1).number(rows.size.toLong(),4)
            rows.forEach { record(batch,0,it.id,it.time,it.payload,if (it.id == "doc00000") "unique🧳 e\u0301 literal % _ \\ joined\ncustom" else "generated ${it.id}") }
            put(batch.finish())
            if (index % 10 == 0) progress("build_batch_$index")
        }
        ok(IndexWire.FINISH,counts=longArrayOf(10000,1,1)); ok(IndexWire.ADMIT,cookie)
        val buildMs = (SystemClock.elapsedRealtimeNanos()-start)/1e6
        result.put("build_ms",buildMs).put("build_samples",1).put("build_docs_per_second",10000000.0/buildMs)
        progress("paginate_10000")
        completePagination(true)
        for (term in listOf("unique🧳","e\u0301","joined\ncustom","%","_","\\")) {
            val found = page(text=term); check(found.rows == listOf(fixture[0]) && !found.more)
        }
        check(page(person="member",trip="trip").rows == oracle.take(50))
        result.put("literal_unicode_checks",6).put("relational_filter_check",true)
        val sorted = pageMs.sorted()
        result.put("page_latency_ms", JSONObject().put("samples",sorted.size).put("p50",sorted[(sorted.size-1)*50/100])
            .put("p95",sorted[(sorted.size-1)*95/100]).put("max",sorted.last()))
            .put("page_percentile_method","lower order statistic at floor((n-1)*p)")
        progress("close_exact_death_local_join")
        closeJoined()
        progress("fresh_owner_reopen_same_cache")
        start = SystemClock.elapsedRealtimeNanos()
        check(open(checkNotNull(secret).copyOf()) == null)
        result.put("reopen_ms",(SystemClock.elapsedRealtimeNanos()-start)/1e6)
        val wrong = cookie.copyOf().also { it[0] = (it[0].toInt() xor 1).toByte() }
        val q = query()
        try {
            command(IndexWire.QUERY,wrong,q) { status, bytes -> check(status == IndexWire.MISMATCH && bytes == null) }
            command(IndexWire.ADMIT,wrong) { status, bytes -> check(status == IndexWire.MISMATCH && bytes == null) }
        } finally { wrong.fill(0); q.fill(0) }
        result.put("wrong_cookie_no_rows",true)
        ok(IndexWire.ADMIT,cookie); completePagination(false); closeJoined()
        progress("wrong_key_open_refusal")
        val wrongKey = checkNotNull(secret).copyOf().also { it[0] = (it[0].toInt() xor 1).toByte() }
        check(open(wrongKey) != null)
        // open's failure callback runs only after production failOpen closes/joins.
        closeJoined()
        result.put("wrong_key_refused",true)
        progress("correct_key_after_failed_open")
        check(open(checkNotNull(secret).copyOf()) == null)
        check(page().rows == oracle.take(50)); closeJoined()
        result.put("correct_key_after_failure",true)
        progress("complete")
    }
    override fun onDestroy() {
        secret?.fill(0); secret = null
        owner?.close { error -> if (error == null) owner = null }
        super.onDestroy()
    }
}
