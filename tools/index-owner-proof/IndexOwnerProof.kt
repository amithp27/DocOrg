package dev.docorg.docorg

import android.content.*
import android.os.*
import dev.docorg.docorg.index.IndexWire
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Actual owner code with host control stubs. No Binder/process/Keystore claim. */
private fun requireCase(ok: Boolean, name: String) { check(ok) { name } }
private fun pump(until: () -> Boolean) {
    val end = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
    while (!until()) {
        if (!Handler.runOne()) Thread.sleep(1)
        check(System.nanoTime() < end) { "Generated owner test deadline" }
    }
    while (Handler.runOne()) { }
}
private fun waitUninterruptibly(latch: CountDownLatch) {
    val end = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
    while (latch.count != 0L) {
        try { check(latch.await(10, TimeUnit.MILLISECONDS) || System.nanoTime() < end) }
        catch (_: InterruptedException) { }
    }
}
private class Worker : Binder() {
    var boots = 0; var opens = 0; var stops = 0
    var bootStatus = IndexWire.OK; var failStop = false; var sawKey = false
    var bootHold: CountDownLatch? = null; val bootEntered = CountDownLatch(1)
    var queryHold: CountDownLatch? = null; val queryEntered = CountDownLatch(1)
    override fun transact(code: Int, input: Parcel, output: Parcel, flags: Int): Boolean {
        if (!isBinderAlive) throw RemoteException()
        input.enforceInterface(IndexWire.TOKEN); IndexWire.Identity.read(input)
        if (code in IndexWire.OPEN..IndexWire.QUERY) input.readLong()
        var status = IndexWire.OK; var bytes: ByteArray? = null
        when (code) {
            IndexWire.BOOT -> { boots++; bootEntered.countDown(); bootHold?.let(::waitUninterruptibly); status = bootStatus }
            IndexWire.OPEN -> {
                input.readString(); val key = IndexWire.bytes(input, 32, false)
                try { requireCase(key.size == 32 && key.all { it == 9.toByte() }, "complete transferred index key"); sawKey = true; opens++ }
                finally { key.fill(0) }
            }
            IndexWire.QUERY -> {
                IndexWire.bytes(input, 1024, false).fill(0); IndexWire.bytes(input, 4096, false).fill(0)
                queryEntered.countDown(); queryHold?.let(::waitUninterruptibly); bytes = byteArrayOf(91, 92, 93)
            }
            IndexWire.STOP -> {
                stops++
                if (failStop) throw RemoteException()
                die()
            }
            else -> error("Unexpected generated RPC")
        }
        IndexWire.end(input); output.writeNoException(); output.writeInt(status); output.writeByteArray(bytes); bytes?.fill(0)
        return true
    }
}
private class Binding(var worker: Worker = Worker()) : Context() {
    var connection: ServiceConnection? = null; var registered = false
    var binds = 0; var unbinds = 0; var bindThrow = false; var bindFalse = false
    var unbindFailures = 0; var killOnUnbind = false
    override fun bindService(intent: Intent, value: ServiceConnection, flags: Int): Boolean {
        binds++; connection = value; registered = !bindFalse
        if (bindThrow) throw IllegalStateException("Generated uncertain bind reply")
        return !bindFalse
    }
    override fun unbindService(value: ServiceConnection) {
        requireCase(value === connection, "exact binding owner")
        unbinds++
        if (unbindFailures-- > 0) throw IllegalStateException("Generated uncertain unbind")
        if (!registered) throw IllegalArgumentException("Not registered")
        registered = false
        if (killOnUnbind) worker.die()
    }
    fun connect() { requireCase(registered, "framework never connects after confirmed unbind"); connection!!.onServiceConnected(ComponentName(), worker) }
}
private fun owner(binding: Binding, validate: () -> Unit = {}): IndexWorkerOwner =
    IndexWorkerOwner(binding, 1, "0".repeat(64), validate)
private fun key() = ByteArray(32) { 9 }
private fun close(value: IndexWorkerOwner) {
    var done = false; var error: Exception? = null
    value.close { error = it; done = true }; pump { done }
    check(error == null) { "Generated close did not join" }
}
private fun opened(binding: Binding): IndexWorkerOwner {
    val value = owner(binding); var done = false; var failure: Exception? = null
    val bytes = key(); value.open("1".repeat(32), bytes) { failure = it; done = true }
    requireCase(bytes.all { it == 0.toByte() }, "caller key zero before async opening")
    binding.connect(); pump { done }; check(failure == null); return value
}
private fun runOwnerCases() {
    Looper.getMainLooper(); var cases = 0
    run {
        val binding = Binding(); val value = owner(binding); var callbacks = 0; val bytes = key()
        value.open("invalid", bytes) { requireCase(it != null && bytes.all { byte -> byte == 0.toByte() }, "invalid open settled/wiped"); callbacks++ }
        requireCase(callbacks == 1 && binding.binds == 0, "invalid open no bind")
        close(value); cases++
    }
    run {
        val binding = Binding(); val value = owner(binding) { error("Generated authority revoked") }; var callbacks = 0
        value.open("1".repeat(32), key()) { requireCase(it != null, "authority rejected"); callbacks++ }
        requireCase(callbacks == 1 && binding.binds == 0, "authority failure settled")
        close(value); cases++
    }
    run {
        val binding = Binding(); val value = owner(binding); var first = 0; var second = 0
        value.open("1".repeat(32), key()) { requireCase(it == null, "original opening survives duplicate"); first++ }
        value.open("1".repeat(32), key()) { requireCase(it != null, "duplicate rejected"); second++ }
        requireCase(first == 0 && second == 1 && binding.unbinds == 0, "duplicate cannot cancel existing open")
        binding.connect(); pump { first == 1 }; close(value); cases++
    }
    run {
        val binding = Binding(); val value = owner(binding); var opening = 0
        value.open("1".repeat(32), key()) { requireCase(it != null, "preconnect cancellation"); opening++ }
        close(value); requireCase(opening == 1 && binding.unbinds == 1 && binding.worker.opens == 0, "preconnect unbind before key")
        cases++
    }
    run {
        val binding = Binding().apply { bindThrow = true; unbindFailures = 1 }; val value = owner(binding); var calls = 0
        value.open("1".repeat(32), key()) { requireCase(it != null, "uncertain bind retained"); calls++ }
        requireCase(calls == 1 && binding.registered, "first failed unbind stays owned")
        binding.connect(); pump { !binding.worker.isBinderAlive }
        close(value); requireCase(binding.worker.opens == 0 && binding.worker.stops == 1, "late connection boot-stop without key")
        cases++
    }
    run {
        val worker = Worker().apply { bootStatus = IndexWire.BUSY }; val binding = Binding(worker).apply { killOnUnbind = true }
        val value = owner(binding); var done = false
        value.open("1".repeat(32), key()) { requireCase(it != null, "failed boot rejected"); done = true }
        binding.connect(); pump { done }; close(value)
        requireCase(binding.unbinds == 1 && !worker.isBinderAlive && worker.opens == 0, "failed boot cleanup transition")
        cases++
    }
    run {
        val worker = Worker().apply { bootHold = CountDownLatch(1) }; val binding = Binding(worker); val value = owner(binding)
        var opened = false; var closed = false
        value.open("1".repeat(32), key()) { requireCase(it != null, "closed while booting"); opened = true }
        binding.connect(); pump { worker.bootEntered.count == 0L }
        value.close { requireCase(it == null, "late BOOT close joined"); closed = true }
        requireCase(!closed, "BOOT pending not released")
        worker.bootHold!!.countDown(); pump { opened && closed }
        requireCase(worker.opens == 0 && worker.stops == 1, "late BOOT never sends key")
        cases++
    }
    run {
        val binding = Binding(); val value = opened(binding); var result: ByteArray? = null; var calls = 0
        value.command(IndexWire.QUERY, byteArrayOf(1), byteArrayOf(2, 3, 4)) { status, bytes, failure ->
            requireCase(status == IndexWire.OK && failure == null && bytes!!.contentEquals(byteArrayOf(91, 92, 93)), "query delivered")
            result = bytes; calls++
        }
        pump { calls == 1 }; requireCase(result!!.all { it == 0.toByte() }, "borrowed result wiped after callback")
        close(value); cases++
    }
    run {
        val worker = Worker().apply { queryHold = CountDownLatch(1) }; val binding = Binding(worker); val value = opened(binding)
        var calls = 0; var closed = false
        value.command(IndexWire.QUERY, byteArrayOf(1), byteArrayOf(2, 3, 4)) { status, bytes, failure ->
            requireCase(status == IndexWire.INTERRUPTED && bytes == null && failure != null, "pending query settles on death"); calls++
        }
        pump { worker.queryEntered.count == 0L }; worker.die(); pump { calls == 1 }
        value.close { requireCase(it == null, "local data join after death"); closed = true }
        requireCase(!closed, "death alone cannot join blocked local work")
        worker.queryHold!!.countDown(); pump { closed }
        requireCase(calls == 1 && Parcel.createdArrays.filter { it.size == 3 }.all { bytes -> bytes.all { it == 0.toByte() } }, "late buffers zero/no second completion")
        cases++
    }
    run {
        val worker = Worker().apply { failStop = true }; val binding = Binding(worker); val value = opened(binding)
        var failures = 0
        value.close { requireCase(it != null, "timeout first callback"); throw IllegalStateException("Generated consumer failure") }
        value.close { requireCase(it != null, "timeout second callback"); failures++ }
        pump { worker.stops == 1 }; while (Handler.runOne()) { }
        Handler.expire(); requireCase(failures == 1 && worker.isBinderAlive, "timeout attempts every consumer without death claim")
        worker.failStop = false; close(value)
        requireCase(worker.stops == 2, "failed STOP explicit retry")
        cases++
    }
    run {
        val binding = Binding(); val value = opened(binding); var later = 0
        value.close { throw IllegalStateException("Generated close consumer failure") }
        value.close { requireCase(it == null, "second close joins"); later++ }
        pump { later == 1 }; close(value); cases++
    }
    requireCase(cases == 11, "all lifecycle cases")
    println("PASS_INDEX_OWNER cases=$cases native_binder=NOT_RUN process_death=SIMULATED")
}

fun main() {
    try { runOwnerCases(); runBridgeCases(); runHandleCases() } catch (failure: Throwable) { failure.printStackTrace(); kotlin.system.exitProcess(1) }
}

private class BridgeResult: MethodChannel.Result {
    var count = 0; var error: String? = null; var value: Any? = null; var absent = false
    override fun success(reply: Any?) { count++; value = reply }
    override fun error(code: String, message: String?, details: Any?) { count++; error = code }
    override fun notImplemented() { count++; absent = true }
}
private val fixtureHandles = mutableMapOf<MethodChannel,String>()
private fun freshHandle(channel: MethodChannel): String {
    val reply = BridgeResult()
    channel.handler!!.onMethodCall(MethodCall("claimHandle", mapOf(
        "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })), reply)
    check(reply.count == 1 && reply.error == null && reply.value is String) { "Native claim failed" }
    val value = reply.value as String
    fixtureHandles[channel] = value
    return value
}
private fun invoke(channel: MethodChannel, method: String, vararg args: Pair<String,Any>): BridgeResult {
    val values = mapOf(*args).toMutableMap()
    if(!values.containsKey("handle") && method != "claimHandle") {
        if(method == "open" && !fixtureHandles.containsKey(channel)) freshHandle(channel)
        values["handle"] = fixtureHandles[channel] ?: "0".repeat(32)
    }
    val result = BridgeResult(); channel.handler!!.onMethodCall(MethodCall(method, values), result); return result
}
private fun runBridgeCases() {
    var cases = 0
    fun arguments(bytes: ByteArray = key()) = arrayOf<Pair<String,Any>>("key" to bytes, "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> error("Generated denied root") }, { _, _, _ -> false })
        val denied = invoke(channel, "claimHandle", "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })
        requireCase(denied.error != null && binding.binds == 0, "claim requires root authority")
        val bytes = key(); val reply = invoke(channel, "open", "handle" to "0".repeat(31) + "1", *arguments(bytes))
        requireCase(reply.count == 1 && reply.error == "index_unavailable" && bytes.all { it == 0.toByte() } && binding.binds == 0, "root admission before key bind")
        bridge.destroy { check(it == null) }; cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 2 }, { _, _, _ -> true })
        val bytes = ByteArray(31) { 9 }; val reply = invoke(channel, "open", *arguments(bytes))
        requireCase(reply.count == 1 && reply.error != null && bytes.all { it == 0.toByte() } && binding.binds == 0, "malformed key wiped")
        bridge.destroy { check(it == null) }; cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel(); var active = true
        val bridge = ExperimentalIndexBridge(binding, channel, { locator, store -> check(locator == "1".repeat(32) && store.all { it == 2.toByte() }); 2 }, { _, _, generation -> active && generation == 2L })
        val bytes = key(); val reply = invoke(channel, "open", *arguments(bytes)); binding.connect(); pump { reply.count == 1 }
        requireCase(reply.error == null && bytes.all { it == 0.toByte() }, "authenticated open")
        val query = invoke(channel, "command", "code" to IndexWire.QUERY, "first" to byteArrayOf(1), "second" to byteArrayOf(2))
        pump { query.count == 1 }; val returned = (query.value as Map<*, *>)["bytes"] as ByteArray
        requireCase(query.error == null && returned.contentEquals(byteArrayOf(91,92,93)), "result copied before borrowed wipe")
        active = false
        val stale = invoke(channel, "command", "code" to IndexWire.QUERY)
        requireCase(stale.count == 1 && stale.error != null, "revoked root refuses query")
        var done = false; bridge.destroy { check(it == null); done = true }; pump { done }
        requireCase(channel.handler == null, "destroy removes handler"); cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 1 }, { _, _, _ -> true })
        val original = invoke(channel, "open", *arguments()); val bytes = key()
        val duplicate = invoke(channel, "open", *arguments(bytes))
        requireCase(duplicate.count == 1 && duplicate.error != null && bytes.all { it == 0.toByte() }, "duplicate bridge open refused/wiped")
        binding.connect(); pump { original.count == 1 }; requireCase(original.error == null, "duplicate preserves first open")
        val closed = invoke(channel,"close"); pump { closed.count == 1 }; requireCase(closed.error == null, "close joins"); cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 1 }, { _, _, _ -> true })
        val unknown = invoke(channel, "unknown")
        requireCase(unknown.count == 1 && unknown.absent, "unknown method absent")
        var done = false; bridge.destroy { check(it == null); done = true }; check(done); cases++
    }
    run {
        val worker = Worker().apply { failStop = true }; val binding = Binding(worker); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 1 }, { _, _, _ -> true })
        val opened = invoke(channel, "open", *arguments()); binding.connect(); pump { opened.count == 1 }
        val firstClose = invoke(channel, "close"); pump { worker.stops == 1 }; Handler.expire(); pump { firstClose.count == 1 }
        requireCase(firstClose.error == "index_cleanup_pending", "timeout retained")
        val blocked = invoke(channel, "open", *arguments()); requireCase(blocked.error == "index_cleanup_pending", "pending owner blocks replacement")
        worker.failStop = false
        val retry = invoke(channel, "close"); pump { retry.count == 1 }; requireCase(retry.error == null, "explicit retained cleanup retry")
        bridge.destroy { check(it == null) }; cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 1 }, { _, _, _ -> true })
        val oldOpen = invoke(channel, "open", *arguments()); var next: BridgeResult? = null
        bridge.revokeAll { error -> check(error == null); freshHandle(channel); next = invoke(channel, "open", *arguments()) }
        pump { next != null && oldOpen.count == 1 }
        requireCase(oldOpen.error != null && next!!.count == 0 && binding.registered, "old opening cannot revoke reentrant replacement")
        binding.connect(); pump { next!!.count == 1 }; requireCase(next!!.error == null, "replacement opening survives old callback")
        val closed = invoke(channel, "close"); pump { closed.count == 1 }; check(closed.error == null)
        bridge.destroy { check(it == null) }; cases++
    }
    run {
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> 1 }, { _, _, _ -> true })
        val first = invoke(channel, "open", *arguments()); binding.connect(); pump { first.count == 1 }
        val old = fixtureHandles[channel]!!
        val closed = invoke(channel,"close"); pump { closed.count == 1 }
        // The fake worker stands for a newly started native process after exact death.
        val nextBinding = Binding()
        val nextChannel = MethodChannel()
        val replacement = ExperimentalIndexBridge(nextBinding, nextChannel, { _, _ -> 1 }, { _, _, _ -> true })
        freshHandle(nextChannel)
        val next = invoke(nextChannel,"open",*arguments()); nextBinding.connect(); pump { next.count == 1 }; check(next.error == null)
        val stale = invoke(nextChannel,"command","handle" to old,"code" to IndexWire.QUERY)
        requireCase(stale.error != null, "stale handle cannot query replacement")
        val staleClose = invoke(nextChannel,"close","handle" to old)
        requireCase(staleClose.error == null && nextBinding.worker.isBinderAlive, "stale close cannot revoke replacement")
        val query = invoke(nextChannel,"command","code" to IndexWire.QUERY,"first" to byteArrayOf(1),"second" to byteArrayOf(2))
        pump { query.count == 1 }; requireCase(query.error == null, "replacement survives old control token")
        val done = invoke(nextChannel,"close");pump { done.count == 1 };check(done.error == null)
        replacement.destroy { check(it == null) };bridge.destroy { check(it == null) };cases++
    }
    println("PASS_INDEX_BRIDGE cases=$cases native_binder=NOT_RUN")
}

/** Production bridge/owner calls on generated host shims, not Android Binder. */
private fun runHandleCases() {
    var cases = 0
    fun arguments(bytes: ByteArray = key()) = arrayOf<Pair<String,Any>>(
        "key" to bytes, "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })
    val firstBinding = Binding(); val firstChannel = MethodChannel()
    val firstBridge = ExperimentalIndexBridge(firstBinding, firstChannel, { _, _ -> 1 }, { _, _, _ -> true })
    val secondBinding = Binding(); val secondChannel = MethodChannel()
    val secondBridge = ExperimentalIndexBridge(secondBinding, secondChannel, { _, _ -> 1 }, { _, _, _ -> true })
    fun reject(channel: MethodChannel, token: String, bytes: ByteArray = key()) {
        val result = invoke(channel, "open", "handle" to token, *arguments(bytes))
        requireCase(result.count == 1 && result.error != null && bytes.all { it == 0.toByte() }, "rejected handle wipes transferred key")
    }
    fun openClose(channel: MethodChannel, binding: Binding, token: String) {
        binding.worker = Worker()
        val bytes = key()
        val opened = invoke(channel, "open", "handle" to token, *arguments(bytes))
        requireCase(bytes.all { it == 0.toByte() }, "admitted key wiped synchronously")
        binding.connect(); pump { opened.count == 1 }
        requireCase(opened.error == null && binding.worker.opens == 1, "actual bridge/owner full open acknowledged")
        val closed = invoke(channel, "close", "handle" to token); pump { closed.count == 1 }
        requireCase(closed.error == null && !binding.worker.isBinderAlive && !binding.registered, "actual exact close joined")
    }
    // No caller-generated token can acquire the process-wide ownership slot.
    reject(firstChannel, "0".repeat(31) + "1"); cases++
    val older = freshHandle(firstChannel)
    val newer = freshHandle(secondChannel)
    requireCase(older.take(16) == newer.take(16) &&
        newer.takeLast(16).toLong(16) == older.takeLast(16).toLong(16) + 1,
        "two bridge instances share monotonic process issuance")
    requireCase(firstBinding.binds == 0 && secondBinding.binds == 0, "claim owns no worker/file/binding")
    reject(firstChannel, older)
    reject(secondChannel, (if(newer[0] == '0') "1" else "0") + newer.drop(1))
    reject(secondChannel, newer.take(16) + (newer.takeLast(16).toLong(16) + 1).toString(16).padStart(16,'0'))
    openClose(secondChannel, secondBinding, newer)
    reject(secondChannel, newer); cases++
    val malformed = freshHandle(firstChannel)
    reject(firstChannel, malformed, ByteArray(31) { 9 })
    reject(firstChannel, malformed) // Invalid key still consumed this exact claim.
    cases++
    // A dropped claim response allocates no slot and cannot block a fresh claim.
    var dropped: String? = null
    firstChannel.handler!!.onMethodCall(MethodCall("claimHandle", mapOf(
        "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })), object: MethodChannel.Result {
        override fun success(value: Any?) { dropped = value as String }
        override fun error(code: String, message: String?, details: Any?) { error(code) }
        override fun notImplemented() { error("claim unsupported") }
    })
    requireCase(dropped != null && firstBinding.binds == 0, "lost claim reply owns no resource")
    val replacement = freshHandle(secondChannel)
    reject(firstChannel, dropped!!)
    secondBinding.worker = Worker()
    val pending = invoke(secondChannel, "open", "handle" to replacement, *arguments())
    secondBinding.connect(); pump { pending.count == 1 }; check(pending.error == null)
    val staleClose = invoke(firstChannel, "close", "handle" to dropped!!)
    requireCase(staleClose.error == null && secondBinding.worker.isBinderAlive, "stale claim close cannot revoke fresh owner")
    val blockedClaim = invoke(firstChannel, "claimHandle", "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })
    requireCase(blockedClaim.error != null && secondBinding.worker.isBinderAlive, "active exact owner blocks new claim")
    val joined = invoke(secondChannel, "close", "handle" to replacement); pump { joined.count == 1 }; check(joined.error == null)
    cases++
    run {
        var allowed = true
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel,
            { _, _ -> check(allowed) { "Generated root changed after claim" }; 1 }, { _, _, _ -> allowed })
        val token = freshHandle(channel)
        allowed = false
        reject(channel, token)
        requireCase(binding.binds == 0, "open rechecks native root after key-free claim")
        allowed = true
        reject(channel, token) // Rejected root attempt consumed the one-use claim.
        bridge.destroy { check(it == null) }
        cases++
    }
    run {
        var liveGeneration = 7L
        val binding = Binding(); val channel = MethodChannel()
        val bridge = ExperimentalIndexBridge(binding, channel, { _, _ -> liveGeneration }, { _, _, g -> g == liveGeneration })
        val issued = freshHandle(channel)
        liveGeneration++ // authorize still succeeds; claim generation must fence it.
        reject(channel, issued)
        requireCase(binding.binds == 0, "pure generation change refuses before allocation")
        val wrongStore = freshHandle(channel)
        val storeKey = key()
        val foreignStore = invoke(channel, "open", "handle" to wrongStore,
            "key" to storeKey, "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 3 })
        requireCase(foreignStore.error != null && storeKey.all { it == 0.toByte() }, "claim store binding refuses/wipes")
        val wrongEnrollment = freshHandle(channel)
        val locatorKey = key()
        val foreignLocator = invoke(channel, "open", "handle" to wrongEnrollment,
            "key" to locatorKey, "enrollment" to "2".repeat(32), "store" to ByteArray(16) { 2 })
        requireCase(foreignLocator.error != null && locatorKey.all { it == 0.toByte() }, "claim locator binding refuses/wipes")
        val crossBridge = freshHandle(channel)
        reject(firstChannel, crossBridge)
        requireCase(binding.binds == 0 && firstBinding.registered == false, "claim cannot move between live bridge instances")
        val ownUnused = freshHandle(channel)
        bridge.revokeAll { check(it == null) }
        reject(channel, ownUnused)
        val replacementClaim = freshHandle(firstChannel)
        bridge.destroy { check(it == null) }
        openClose(firstChannel, firstBinding, replacementClaim)
        cases++
    }
    var last = fixtureHandles.values.maxBy { it.takeLast(16).toLong(16) }
    // More than 10,000 real claim/open/connect/OPEN-ACK/close/worker-death joins.
    // Calls go through compiled ExperimentalIndexBridge and IndexWorkerOwner.
    for (i in 0 until 10001) {
        val channel = if(i % 2 == 0) firstChannel else secondChannel
        val binding = if(i % 2 == 0) firstBinding else secondBinding
        val token = freshHandle(channel)
        requireCase(token.take(16) == last.take(16) &&
            token.takeLast(16).toLong(16) > last.takeLast(16).toLong(16), "never-reused process handle")
        openClose(channel, binding, token)
        last = token
    }
    cases++
    // Advance only forward to the finite safe-integer boundary. No production
    // reset/test API is exposed, and this JVM exits after the exhaustion check.
    val counter = ExperimentalIndexBridge::class.java.getDeclaredField("issuedCounter").apply { isAccessible = true }
    counter.setLong(null, 9007199254740990L)
    val maximum = freshHandle(firstChannel)
    requireCase(maximum.takeLast(16).toLong(16) == 9007199254740991L, "maximum counter issued exactly once")
    openClose(firstChannel, firstBinding, maximum)
    val exhausted = invoke(secondChannel, "claimHandle", "enrollment" to "1".repeat(32), "store" to ByteArray(16) { 2 })
    requireCase(exhausted.error != null && counter.getLong(null) == 9007199254740991L, "counter exhaustion fails closed without wrap")
    reject(firstChannel, maximum); cases++
    firstBridge.destroy { check(it == null) }; secondBridge.destroy { check(it == null) }
    requireCase(cases == 8, "all handle boundary groups")
    println("PASS_INDEX_HANDLES cases=$cases cycles=10001 native_binder=NOT_RUN process_death=SIMULATED")
}
