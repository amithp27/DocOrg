package dev.docorg.docorg

import android.os.Build
import android.content.Intent
import android.content.Context
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.app.KeyguardManager
import android.os.SystemClock
import dev.docorg.docorg.storage.ExperimentalIdleSessionGrace
import android.view.WindowManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import java.io.IOException
import java.io.InputStream
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import java.util.concurrent.atomic.AtomicLong
import dev.docorg.docorg.storage.ExperimentalMigrationPair
import dev.docorg.docorg.storage.ExperimentalPreservationBridgeOwner
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Debug-only, newly generated test stores. No arbitrary paths, real intake or keys. */
class CatalogBridgeProbeActivity : FlutterActivity() {
    // Temporary product policy; probes/normal builds keep strict lifecycle rules.
    private val entryOnlySession get() = BuildConfig.DOCSAFE_ENTRY_ONLY_SESSION
    private class SessionRevoked : IOException("Session revoked")
    private class Session(val token: String, val fixture: String, val epoch: Long, val lease: ExperimentalStorageCoordinator.Lease,
        val enrollment: String? = null, val storeId: ByteArray? = null, val rootGeneration: Long? = null) {
        val cancelled = AtomicBoolean(false)
        var writer: ExperimentalStorageCoordinator.Lease.ObjectWrite? = null
        var reader: InputStream? = null
        var preservation: ExperimentalPreservationBridgeOwner? = null
        var readBytes = 0L
        // Bounded to this exact source opening. Exhaustion permanently closes
        // migration admission for it; a new opening starts with a fresh budget.
        val migrationAdmissionReceipts = linkedMapOf<String, Boolean>()
        var migrationAdmissionClosed = false
    }
    private val current = AtomicReference<Session?>()
    private val migration = AtomicReference<ExperimentalMigrationPair<Session>?>()
    // IO-confined exact allocation owner, retained even when the open reply or
    // post-allocation validation fails. Bounded by existing fixture admission.
    private class MigrationAllocation(val source: Session, val nonce: String) {
        var target: Session? = null
        var pair: ExperimentalMigrationPair<Session>? = null
        var finished = false
        var uncertainAcquire = false
    }
    private var migrationAllocation: MigrationAllocation? = null
    private val allocationRejectionPending = AtomicBoolean(false)
    private val allocationCleanupPending = AtomicBoolean(false)
    private val pending = AtomicBoolean(false)
    private val cancellationPending = AtomicBoolean(false)
    private val foreground = AtomicBoolean(false)
    private val foregroundEpoch = AtomicLong(0)
    private val main = Handler(Looper.getMainLooper())
    private var idleGrace: ExperimentalIdleSessionGrace? = null
    private var idleExpiry: Runnable? = null
    private var screenReceiver: BroadcastReceiver? = null
    private fun clearIdleGrace() {
        idleExpiry?.let { main.removeCallbacks(it) }
        idleExpiry = null
        idleGrace = null
    }
    private fun revokeSession() {
        clearIdleGrace()
        if(::indexBridge.isInitialized)indexBridge.revokeAll{}
        if(::packedStoreBridge.isInitialized)packedStoreBridge.revokeAll{}
        if(::documentSources.isInitialized)documentSources.revokeAllSources{}
        foregroundEpoch.incrementAndGet()
        val pair = migration.get()
        val sessions = pair?.let { listOf(it.source(), it.target()) } ?: listOfNotNull(current.get())
        sessions.forEach { revokeMember(it) }
        io.post {
            try {
                if (pair != null) closePair(pair, closeSource = true)
                else sessions.forEach { it.lease.invalidateAndAwait(); closeSession(it) }
            } catch (_: Exception) { /* Exact failed owners remain retained. */ }
        }
        if (::rootBridge.isInitialized) rootBridge.pause()
    }
    private fun registerScreenLock() {
        if(screenReceiver != null)return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                if (intent?.action == Intent.ACTION_SCREEN_OFF && !entryOnlySession) {
                    foreground.set(false)
                    if (::privateViews.isInitialized) privateViews.revokeAll {}
                    revokeSession()
                }
            }
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, IntentFilter(Intent.ACTION_SCREEN_OFF), Context.RECEIVER_NOT_EXPORTED)
        else registerReceiver(receiver, IntentFilter(Intent.ACTION_SCREEN_OFF))
        screenReceiver = receiver
    }

    private lateinit var thread: HandlerThread
    private lateinit var io: Handler
    private lateinit var indexBridge: ExperimentalIndexBridge
    private lateinit var rootBridge: ExperimentalRootKeyBridge
    private lateinit var packedStoreBridge: ExperimentalPackedStoreBridge
    private lateinit var documentSources: ExperimentalDocumentSourceBridge
    private lateinit var privateViews: ExperimentalPrivateViewBridge
    private lateinit var archives: ExperimentalArchiveDestinationBridge
    private lateinit var recoveryFiles:ExperimentalRecoveryFileBridge
    private lateinit var shareTargets:ExperimentalShareTargetBridge
    private lateinit var originalTargets:ExperimentalOriginalTargetBridge
    private lateinit var archiveHandoff:ExperimentalArchiveHandoffBridge
    private lateinit var restoreFiles:ExperimentalRestoreFileBridge
    private lateinit var localRepair:ExperimentalLocalRepairBridge
    private lateinit var channel: MethodChannel
    private lateinit var devicePreferences: ExperimentalDevicePreferencesBridge
    private lateinit var reminderNotifications: ExperimentalReminderNotificationsBridge
    // Confined to io; these paths were created by this exact probe instance.
    private val fixtures = linkedMapOf<String, Path>()
    private val retainedFixtures = linkedSetOf<String>()
    private val preservationFixtures = linkedSetOf<String>()
    private val closedTokens = java.util.Collections.synchronizedSet(linkedSetOf<String>())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (BuildConfig.DOCSAFE_ISOLATED_TEST_AUTH &&
            packageName == "dev.docorg.docorg.workflowtest" &&
            Build.VERSION.SDK_INT >= 30 &&
            intent.getBooleanExtra("docsafe_archive_rename_probe", false)) {
            Thread {
                try {
                    android.util.Log.i("DocSafeArchiveRenameProof",
                        dev.docorg.docorg.storage.ExperimentalArchiveRenameProof.run(noBackupFilesDir.canonicalFile.toPath()))
                } catch (failure: Throwable) {
                    android.util.Log.i("DocSafeArchiveRenameProof", "FAIL_ARCHIVE_RENAME type=${failure.javaClass.simpleName}")
                }
            }.start()
        }
        rootBridge = ExperimentalRootKeyBridge(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "docsafe.synthetic.root_custody"), ::invalidateEnrolledStorage).also { it.entryOnlySession = entryOnlySession }
        packedStoreBridge=ExperimentalPackedStoreBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.packed_store"),rootBridge,
            admitted=false) // Prerequisite transport ONLY. Explicit future pilot/Session activation required.
        if (BuildConfig.DOCSAFE_PERSISTENT_INDEX_PILOT) {
            indexBridge = ExperimentalIndexBridge(this,
                MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.index"),
                { enrollment, store -> rootBridge.authorizeStore(enrollment, store, false) },
                rootBridge::acceptsStore)
        }
        // Synthetic test UID only: permit layout screenshots of generated data.
        if (!rootBridge.isIsolatedWorkflowTest) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        archives = ExperimentalArchiveDestinationBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.archive_destination"),rootBridge)
        recoveryFiles=ExperimentalRecoveryFileBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.recovery_files"),rootBridge,
            generatedSaveAdmitted=true) // Generated-wallet debug target only; no production/source admission.
        archiveHandoff=ExperimentalArchiveHandoffBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.archive_handoff"),
            rootBridge,archives::authorizePublishedRead,
            admitted=true) // Generated-wallet debug target only; no production/source admission.
        shareTargets=ExperimentalShareTargetBridge(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.share_target"),rootBridge)
        originalTargets=ExperimentalOriginalTargetBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.original_target"),
            rootBridge, admitted=BuildConfig.DOCSAFE_SOURCE_PILOT) // Explicit debug pilot only.
        restoreFiles=ExperimentalRestoreFileBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.restore_files"),
            admitted=true) // Generated-only reviewed restore; no production/physical admission.
        localRepair=ExperimentalLocalRepairBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.local_repair"),
            admitted=true) // Generated-only owned Recover; no production/physical admission.
        documentSources = ExperimentalDocumentSourceBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "docsafe.experimental.document_source"),rootBridge)
        privateViews = ExperimentalPrivateViewBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"docsafe.experimental.private_view"),rootBridge).also { it.entryOnlySession = entryOnlySession }
        thread = HandlerThread("DocSafe ciphertext storage").apply { start() }
        io = Handler(thread.looper)
        devicePreferences = ExperimentalDevicePreferencesBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
                "docsafe.experimental.device_preferences"), io)
        reminderNotifications = ExperimentalReminderNotificationsBridge(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
                "docsafe.experimental.reminders"), io)
        registerScreenLock()
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "docsafe.synthetic.catalog_store")
        channel.setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < 26) { result.error("unsupported", "Android API 26 required for this probe", null); return@setMethodCallHandler }
            if (call.method == "cancel") {
                if (!cancellationPending.compareAndSet(false, true)) { result.error("busy", "Cancellation barrier active", null); return@setMethodCallHandler }
                val suppliedToken = try { token(call) } catch (error: Exception) {
                    cancellationPending.set(false)
                    result.error("storage_failure", error.javaClass.simpleName, null)
                    return@setMethodCallHandler
                }
                val pair = migration.get()
                var admissionFailure: Exception? = null
                var sessions = emptyList<Session>()
                try {
                    if (pair != null || !closedTokens.contains(suppliedToken)) {
                        val selected = requireSession(call, allowCancelled = true)
                        sessions = pair?.let { listOf(it.source(), it.target()) } ?: listOf(selected)
                        sessions.forEach { revokeMember(it) } // Both before queue/barrier.
                    }
                } catch (error: Exception) { admissionFailure = error }
                val admitted = sessions
                val rejected = admissionFailure
                io.post {
                    var failure: Exception? = rejected
                    if (failure == null) {
                        try {
                            if (admitted.size == 2) ExperimentalMigrationPair.join(
                                { admitted[0].lease.invalidateAndAwait(); closeHandles(admitted[0]) },
                                { admitted[1].lease.invalidateAndAwait(); closeHandles(admitted[1]) })
                            else admitted.forEach { it.lease.invalidateAndAwait(); closeHandles(it) }
                        } catch (error: Exception) { failure = error }
                    }
                    cancellationPending.set(false)
                    val error = failure
                    main.post { if (error == null) result.success(null) else result.error("storage_failure", error.javaClass.simpleName, null) }
                }
                return@setMethodCallHandler
            }
            if(call.method == "finishMigrationAllocation") {
                // Ordered behind original open IO, independent of its lost codec
                // reply/pending bit. Exact source+nonce only; never cancel roots.
                if(!allocationCleanupPending.compareAndSet(false, true)) {
                    result.error("busy", "Allocation cleanup already active", null); return@setMethodCallHandler
                }
                io.post {
                    var failure: Exception? = null
                    try { finishMigrationAllocation(call) } catch(error: Exception) { failure = error }
                    allocationCleanupPending.set(false)
                    main.post {
                        if(failure == null) result.success(null)
                        else result.error("allocation_cleanup_required", "Exact allocation remains retained", null)
                    }
                }
                return@setMethodCallHandler
            }
            // One ordinary message in flight: bound queued ciphertext memory.
            if (!pending.compareAndSet(false, true)) {
                if(call.method == "openMigrationPair" && allocationRejectionPending.compareAndSet(false, true)) {
                    io.post {
                        try { recordMigrationAttempt(call) } catch(_: Exception) { /* Unknown/malformed stays refusal. */ }
                        allocationRejectionPending.set(false)
                        main.post { result.error("busy", "Another bounded storage call is active", null) }
                    }
                } else result.error("busy", "Another bounded storage call is active", null)
                return@setMethodCallHandler
            }
            val epoch = foregroundEpoch.get()
            io.post {
                var value: Any? = null
                var failure: Exception? = null
                var headOwner: Session? = null
                try {
                    if (call.method == "head") headOwner = requireSession(call)
                    value = execute(call, epoch)
                } catch (error: Exception) { failure = error }
                pending.set(false)
                val error = failure
                val response = value
                main.post { deliverStorageReply(call, headOwner, error, response, result) }
            }
        }
    }

    /** No disk IO on main: the IO branch checked the physical lease; now
     * recheck exact token/root/foreground ownership immediately before delivery. */
    private fun deliverStorageReply(call: MethodCall, headOwner: Session?, error: Exception?,
        response: Any?, result: MethodChannel.Result) {
        if (error == null && call.method == "head") {
            try {
                if (requireSession(call) !== headOwner) throw SessionRevoked()
                result.success(response)
            } catch (revoked: Exception) {
                result.error("session_revoked", revoked.javaClass.simpleName, null)
            }
        } else if (error == null) result.success(response)
        else result.error(if (error is SessionRevoked) "session_revoked" else if (call.method == "commit") "commit_uncertain" else "storage_failure", error.javaClass.simpleName, null)
    }

    private fun invalidateEnrolledStorage(complete: (Exception?) -> Unit) {
        val groups=mutableListOf<ExperimentalJoinedInvalidation.Group>()
        if(::indexBridge.isInitialized)groups.add { done ->indexBridge.revokeAll{done.complete(it)} }
        if(::packedStoreBridge.isInitialized)groups.add { done ->packedStoreBridge.revokeAll{done.complete(it)} }
        // Each starter revokes synchronously, then joins independently. Never
        // delay another reader's wipe/interrupt behind a stalled archive close.
        if(::documentSources.isInitialized)groups.add { done ->documentSources.revokeReaders{done.complete(it)} }
        if(::recoveryFiles.isInitialized)groups.add { done ->recoveryFiles.revokeAll{done.complete(it)} }
        // Portable restore inputs are explicitly user-selected, read-only and
        // independent of enrolled-root authentication. Keep their exact owner
        // through old-root release; otherwise deferred restore cancels its own
        // archive. Route cancellation, Activity pause/destroy retain their own
        // joined restore-input revocation paths below.
        if(::localRepair.isInitialized)groups.add { done ->localRepair.revokeAll{done.complete(it)} }
        if(::archives.isInitialized)groups.add { done ->archives.revokeAll{done.complete(it)} }
        if(::archiveHandoff.isInitialized)groups.add { done ->archiveHandoff.revokeAll{done.complete(it)} }
        if(::originalTargets.isInitialized)groups.add { done ->originalTargets.revokeAll{done.complete(it)} }
        if(::privateViews.isInitialized)groups.add { done ->privateViews.revokeAll{done.complete(it)} }
        ExperimentalJoinedInvalidation.join(groups){groupError->main.post {
            invalidateStorageAfterViews{storeError->complete(groupError?:storeError)}
        }}
    }
    private fun invalidateStorageAfterViews(complete: (Exception?) -> Unit) {
        val session = current.get()
        val pair = migration.get()
        if(session?.enrollment == null && pair?.target()?.enrollment == null) { complete(null); return }
        val sessions = pair?.let { listOf(it.source(), it.target()) } ?: listOfNotNull(session)
        sessions.forEach { revokeMember(it) }
        io.post {
            var failure: Exception? = null
            try {
                if(pair != null) closePair(pair, closeSource = true)
                else sessions.forEach { it.lease.invalidateAndAwait(); closeSession(it) }
            } catch(error: Exception) { failure = error }
            main.post { complete(failure) }
        }
    }
    private fun revokeMember(session: Session) {
        val newlyRevoked = session.cancelled.compareAndSet(false, true)
        session.lease.requestCancellation()
        if(newlyRevoked && ::channel.isInitialized) main.post { channel.invokeMethod("revoked", session.token) }
    }
    private fun token(call: MethodCall): String {
        val value = call.argument<String>("token") ?: throw IOException("Session token required")
        check(value.matches(Regex("[0-9a-f]{32}")))
        return value
    }
    private fun requireSession(call: MethodCall, allowCancelled: Boolean = false): Session {
        val supplied = token(call)
        val pair = migration.get()
        if(!allowCancelled && pair == null && migrationAllocation?.finished == false) throw SessionRevoked()
        val active = if(pair == null) {
            if(call.argument<String>("pair") != null) throw SessionRevoked()
            val selected = current.get() ?: throw SessionRevoked()
            if(selected.token != supplied) throw SessionRevoked()
            selected
        } else {
            if(current.get() !== pair.source()) throw SessionRevoked()
            val selected = if(allowCancelled) pair.cleanupMember(call.argument<String>("pair"), supplied)
                else pair.member(call.argument<String>("pair"), supplied)
            pair.checkMethod(selected, call.method)
            selected
        }
        if (!allowCancelled) validateSession(active)
        return active
    }
    private fun validateSession(session: Session) {
        migration.get()?.let { pair ->
            if(session === pair.target()) {
                if(current.get() !== pair.source()) throw SessionRevoked()
                validateSession(pair.source())
            }
        }
        if(session.cancelled.get() || !foreground.get() || session.epoch!=foregroundEpoch.get())throw SessionRevoked()
        if(session.enrollment!=null && !rootBridge.acceptsStore(session.enrollment,session.storeId!!,session.rootGeneration!!)) throw SessionRevoked()
    }
    private fun objectId(call: MethodCall): String {
        val id = call.argument<String>("id") ?: throw IOException("Object ID required")
        check(id.matches(Regex("[0-9a-f]{32}")))
        return id
    }
    private fun bytes(call: MethodCall, name: String, optional: Boolean = false): ByteArray? {
        val value = call.argument<ByteArray>(name)
        if (optional && value == null) return null
        check(value != null && value.isNotEmpty() && value.size <= 65536) { "Message byte bounds" }
        return value
    }
    private fun openFixture(id: String, epoch: Long, enrollment: String? = null, storeId: ByteArray? = null, rootGeneration: Long? = null): Map<String, String> {
        check(foreground.get() && epoch == foregroundEpoch.get() && current.get() == null)
        val root = fixtures[id] ?: throw IOException("Unknown synthetic fixture")
        val session = Session(UUID.randomUUID().toString().replace("-", ""), id, epoch, StorageProofIo.acquire(root), enrollment,storeId,rootGeneration)
        session.preservation = ExperimentalPreservationBridgeOwner(session.lease, root) { validateSession(session) }
        current.set(session)
        // Backgrounding may have raced slow acquire. Never return a usable lease.
        if (!foreground.get() || epoch != foregroundEpoch.get() ||
            (enrollment!=null && !rootBridge.acceptsStore(enrollment,storeId!!,rootGeneration!!))) {
            session.cancelled.set(true); session.lease.requestCancellation(); closeSession(session)
            throw IOException("Backgrounded during acquire")
        }
        return mapOf("fixture" to id, "token" to session.token)
    }
    private fun closeHandles(session: Session) {
        var failure: Exception? = null
        try { session.writer?.close(); session.writer = null } catch (error: Exception) { failure = error }
        try { session.reader?.close(); session.reader = null } catch (error: Exception) { if (failure == null) failure = error }
        try { session.preservation?.close() } catch (error: Exception) { if (failure == null) failure = error }
        failure?.let { throw it }
    }
    private fun closeSession(session: Session, clearCurrent: Boolean = true) {
        val partial = migrationAllocation?.takeIf { !it.finished && it.source === session && it.pair == null }
        if(partial != null) {
            check(!partial.uncertainAcquire) { "Unjoined allocation acquisition" }
            partial.target?.let { closeSession(it) }
        }
        closeHandles(session)
        session.lease.close()
        if(clearCurrent) current.compareAndSet(session, null)
        partial?.finished = true
        closedTokens.add(session.token)
        while (closedTokens.size > 16) closedTokens.remove(closedTokens.first())
    }
    private fun closePair(pair: ExperimentalMigrationPair<Session>, closeSource: Boolean) {
        check(migration.get() === pair)
        ExperimentalMigrationPair.join(
            {
                if(closeSource) { pair.source().lease.invalidateAndAwait(); closeSession(pair.source(), clearCurrent = false) }
                else closeHandles(pair.source())
            },
            { closeSession(pair.target()) })
        migration.compareAndSet(pair, null)
        migrationAllocation?.takeIf { it.pair === pair }?.finished = true
        if(closeSource) current.compareAndSet(pair.source(), null)
    }
    private fun recordMigrationAttempt(call: MethodCall): String {
        val sourceToken = token(call)
        val source = current.get() ?: throw IOException("Source opening unavailable")
        check(source.token == sourceToken)
        val nonce = call.argument<String>("attempt") ?: UUID.randomUUID().toString().replace("-", "")
        check(nonce.matches(Regex("[0-9a-f]{32}")) && nonce.any { it != '0' })
        check(!source.migrationAdmissionClosed) { "Source migration admission closed" }
        if(source.migrationAdmissionReceipts.size >= 16) {
            // Publish the no-future-allocation proof BEFORE refusing this 17th
            // request, including ordinary-busy rejection recording above.
            source.migrationAdmissionClosed = true
            throw IOException("Source migration receipt capacity exhausted")
        }
        check(!source.migrationAdmissionReceipts.containsKey(nonce))
        source.migrationAdmissionReceipts[nonce] = false
        return nonce
    }
    private fun finishMigrationAllocation(call: MethodCall) {
        val nonce = call.argument<String>("attempt") ?: throw IOException("Allocation nonce required")
        check(nonce.matches(Regex("[0-9a-f]{32}")) && nonce.any { it != '0' })
        val suppliedSource = token(call)
        val owned = migrationAllocation
        if(owned == null || owned.nonce != nonce || owned.source.token != suppliedSource) {
            val source = current.get() ?: throw IOException("Unknown source opening")
            check(source.token == suppliedSource)
            val receipt = source.migrationAdmissionReceipts[nonce]
            check(receipt != true) { "Replaced resource allocation" }
            if(receipt == false) return // Actual prior ordered no-resource refusal.
            // At exhaustion ONLY, an unknown nonce is also provably resource-free:
            // this source cannot ever admit that queued/future attempt. This ACK
            // closes no handles and grants no root/source/target authority.
            check(source.migrationAdmissionClosed) { "Unknown allocation attempt" }
            return
        }
        if(owned.finished) return // Exact joined receipt; never touches a new source.
        check(current.get() === owned.source)
        check(!owned.uncertainAcquire) { "Unjoined acquire failure" }
        val pair = owned.pair
        if(pair != null) {
            check(migration.get() === pair)
            closePair(pair, closeSource = false)
        } else {
            check(migration.get() == null)
            owned.target?.let { closeSession(it) }
            closeHandles(owned.source)
            owned.finished = true
        }
    }
    private fun openMigrationPair(call: MethodCall, epoch: Long): Map<String, String> {
        val nonce = recordMigrationAttempt(call) // BEFORE ALL fallible admission checks.
        check(migration.get() == null)
        val source = requireSession(call)
        check(source === current.get() && source.writer == null && source.reader == null)
        val sourceHead = source.lease.readHead()
        check(sourceHead != null && sourceHead.size == 129)
        val enrollment = call.argument<String>("enrollment")
        val suppliedStore = call.argument<ByteArray>("store")
        check((enrollment == null) == (suppliedStore == null))
        val store: ByteArray?
        val generation: Long?
        val id: String
        val root: Path
        if(enrollment == null) {
            check(source.enrollment == null && fixtures.size < 4)
            store = null; generation = null
            id = UUID.randomUUID().toString().replace("-", "")
            root = noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-catalog-proof-$id")
        } else {
            check(source.enrollment != null && enrollment.matches(Regex("[0-9a-f]{32}")))
            store = suppliedStore!!.copyOf()
            check(store.size == 16 && store.any { it.toInt() != 0 })
            generation = rootBridge.authorizeStore(enrollment, store, true)
            id = store.joinToString("") { "%02x".format(it.toInt() and 255) }
            root = noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-enrolled-store-$id")
            check(fixtures.size < 16)
        }
        check(id != source.fixture && !fixtures.containsKey(id))
        validateSession(source)
        check(migrationAllocation?.finished != false)
        val allocation = MigrationAllocation(source, nonce)
        migrationAllocation = allocation // BEFORE directory/acquire/publication IO.
        source.migrationAdmissionReceipts[nonce] = true
        Files.createDirectory(root) // Fresh-only, never overwrite/reuse even headless data.
        fixtures[id] = root
        preservationFixtures.add(source.fixture); preservationFixtures.add(id)
        if(enrollment != null) retainedFixtures.add(id)
        StorageProofIo.sync(root.parent)
        val targetToken = UUID.randomUUID().toString().replace("-", "")
        val lease = try { StorageProofIo.acquire(root) } catch(error: Exception) {
            allocation.uncertainAcquire = error.suppressed.isNotEmpty()
            throw error
        }
        val target = Session(targetToken, id, epoch, lease, enrollment, store, generation)
        allocation.target = target // Retain lease before ANY post-acquire failure.
        target.preservation = ExperimentalPreservationBridgeOwner(target.lease, root) { validateSession(target) }
        val pair = ExperimentalMigrationPair(source.token, source, target.token, target)
        allocation.pair = pair
        check(migration.compareAndSet(null, pair))
        // Retain both owners if foreground/root authority changes during allocation.
        validateSession(source); validateSession(target)
        return mapOf("fixture" to id, "token" to target.token, "pair" to pair.token())
    }
    private fun cleanupFixture(id: String) {
        check(!retainedFixtures.contains(id) && !preservationFixtures.contains(id)) { "Retained store cannot be fixture-cleaned" }
        check(current.get()?.fixture != id)
        val root = fixtures[id] ?: throw IOException("Unknown synthetic fixture")
        check(root == root.toRealPath())
        val entries = mutableListOf<Path>()
        Files.newDirectoryStream(root).use { stream -> for (entry in stream) {
            check(entries.size < 100)
            val name = entry.fileName.toString()
            check(name == "coordinator.lock" || name == "head.enc" || name.matches(Regex("[0-9a-f]{32}\\.(enc|pending)")))
            check(Files.isRegularFile(entry, LinkOption.NOFOLLOW_LINKS))
            entries.add(entry)
        } }
        for (entry in entries) Files.delete(entry)
        Files.delete(root)
        fixtures.remove(id)
    }
    private fun execute(call: MethodCall, epoch: Long): Any? {
        if (call.method == "options") return mapOf("automatic" to intent.getBooleanExtra("runSynthetic", false),
            "mode" to (intent.getStringExtra("mode") ?: "normal"),
            "enrollment" to intent.getStringExtra("enrollment"))
        if (call.method == "report") {
            val stage = call.argument<String>("stage") ?: throw IOException("Missing stage")
            check(stage.length <= 96 && stage.matches(Regex("[A-Za-z0-9_]+")))
            val elapsed = call.argument<Number>("elapsed_ms")?.toLong() ?: 0L
            val plainBytes = call.argument<Number>("plain_bytes")?.toLong() ?: 0L
            check(elapsed in 0..3600000 && plainBytes in 0..262144000)
            android.util.Log.i("DocSafeCatalogBridge", "$stage elapsed_ms=$elapsed plain_bytes=$plainBytes")
            return null
        }
        if(call.method=="openEnrolledStore") {
            check(foreground.get() && epoch==foregroundEpoch.get() && current.get()==null)
            val enrollment=call.argument<String>("enrollment") ?: error("Enrollment required")
            check(enrollment.matches(Regex("[0-9a-f]{32}")))
            val store=bytes(call,"store")!!;check(store.size==16 && store.any { it.toInt()!=0 })
            val create=call.argument<Boolean>("create")==true
            val rootGeneration=rootBridge.authorizeStore(enrollment,store,create)
            val id=store.joinToString("") { "%02x".format(it.toInt() and 255) }
            val root=noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-enrolled-store-$id")
            if(create) {
                Files.createDirectory(root) // Never replace/reuse an existing directory.
                StorageProofIo.sync(root.parent)
            } else check(Files.isDirectory(root,LinkOption.NOFOLLOW_LINKS)) { "Missing store; recovery required" }
            check(root==root.toRealPath())
            check(fixtures.containsKey(id) || fixtures.size<16)
            fixtures[id]=root;retainedFixtures.add(id)
            return openFixture(id,epoch,enrollment,store.copyOf(),rootGeneration)
        }
        if (call.method == "create") {
            check(foreground.get() && epoch == foregroundEpoch.get() && fixtures.size < 4 && current.get() == null)
            val id = UUID.randomUUID().toString().replace("-", "")
            val root = Files.createDirectory(noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-catalog-proof-$id")).toRealPath()
            fixtures[id] = root
            return openFixture(id, epoch)
        }
        if (call.method == "reopen") {
            val id=call.argument<String>("fixture") ?: throw IOException("Fixture required")
            check(!retainedFixtures.contains(id)) { "Enrolled store requires authenticated root binding" }
            return openFixture(id,epoch)
        }
        if (call.method == "cleanup") { cleanupFixture(call.argument<String>("fixture") ?: throw IOException("Fixture required")); return null }
        if(call.method == "openMigrationPair") return openMigrationPair(call, epoch)
        if(call.method == "finishMigrationAllocation") { finishMigrationAllocation(call); return null }
        val token = token(call)
        if (call.method in setOf("close", "closeRead", "abortWrite", "finishPreservationSource", "finishPreservation", "finishMigrationPair", "closeEnumeration") && migration.get() == null && closedTokens.contains(token)) return null
        val session = requireSession(call, call.method in setOf("close", "closeRead", "abortWrite", "finishPreservationSource", "finishPreservation", "finishMigrationPair", "closeEnumeration"))
        val preservation = session.preservation ?: throw IOException("Missing preservation owner")
        when (call.method) {
            "finishMigrationPair" -> {
                val pair = migration.get() ?: throw SessionRevoked()
                check(session === pair.target())
                closePair(pair, closeSource = false)
            }
            "pinPreservationSource" -> {
                check(session.writer == null && session.reader == null)
                preservationFixtures.add(session.fixture) // Never teardown/delete source evidence.
                preservation.pin(bytes(call, "expected")!!)
            }
            "finishPreservationSource" -> { check(session.reader == null && session.writer == null); preservation.finishSource() }
            "enumeratePreservation" -> { check(session.reader == null && session.writer == null); return preservation.beginEnumeration(true) }
            "enumerateNamespace" -> { check(session.reader == null && session.writer == null); return preservation.beginEnumeration(false) }
            "nextEnumeration" -> { check(session.reader == null && session.writer == null); return preservation.nextEnumeration() }
            "closeEnumeration" -> { check(session.reader == null && session.writer == null); preservation.closeEnumeration() }
            "beginPreservation" -> {
                check(session.reader == null && session.writer == null)
                preservationFixtures.add(session.fixture) // Failed/partial destination also survives.
                preservation.beginPagedTarget()
                migration.get()?.let { if(session === it.target()) it.preservationBegan() }
            }
            "finishPreservation" -> {
                check(session.reader == null && session.writer == null)
                preservation.finishTarget()
                migration.get()?.let { if(session === it.target()) it.preservationFinished() }
            }
            "beginPreservationWrite" -> {
                check(session.writer == null && session.reader == null)
                session.writer = preservation.beginWrite(objectId(call))
            }
            "openPreservationSourceRead", "openPreservationTargetRead" -> {
                check(session.reader == null && session.writer == null)
                session.reader = if(call.method == "openPreservationSourceRead") preservation.readSource(objectId(call)) else preservation.readTarget(objectId(call))
                session.readBytes = 0
            }
            "beginWrite" -> {
                check(session.writer == null && session.reader == null && !preservation.hasCapability())
                session.writer = session.lease.beginObject(objectId(call), { validateSession(session) }, {})
            }
            "write" -> (session.writer ?: throw IOException("No owned writer")).write(bytes(call, "bytes")!!)
            "finishWrite" -> { val writer = session.writer ?: throw IOException("No owned writer"); writer.finish(); session.writer = null }
            "abortWrite" -> { session.writer?.close(); session.writer = null }
            "openRead" -> { check(session.reader == null && session.writer == null && !preservation.hasCapability()); session.reader = session.lease.readObject(objectId(call)); session.readBytes = 0 }
            "read" -> {
                val input = session.reader ?: throw IOException("No owned reader")
                val buffer = ByteArray(65536)
                val count = input.read(buffer)
                if (count < 0) { input.close(); session.reader = null; return null }
                check(count > 0)
                session.readBytes += count
                check(session.readBytes <= ExperimentalStorageCoordinator.MAX_OBJECT_BYTES)
                return buffer.copyOf(count)
            }
            "closeRead" -> { session.reader?.close(); session.reader = null }
            "head" -> {
                session.lease.checkActive { validateSession(session) }
                val head = session.lease.readHead()
                session.lease.checkActive { validateSession(session) }
                if (requireSession(call) !== session) throw SessionRevoked()
                return head
            }
            "commit" -> session.lease.commitHead(bytes(call, "expected", true), bytes(call, "next")!!, { validateSession(session) }, { validateSession(session) }, {})
            "close" -> {
                val pair = migration.get()
                if(pair == null) closeSession(session)
                else if(session === pair.source()) closePair(pair, closeSource = true)
                else throw IOException("Use exact pair finish")
            }
            else -> throw IOException("Unknown storage method")
        }
        return null
    }
    override fun onResume() {
        super.onResume()
        val grace = idleGrace
        val deviceLocked = (getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager)?.isDeviceLocked != false
        if(grace != null && (deviceLocked || !grace.canResume(current.get(), SystemClock.elapsedRealtime()))) revokeSession()
        clearIdleGrace()
        foreground.set(true)
        if (::rootBridge.isInitialized) rootBridge.resume()
        if(::packedStoreBridge.isInitialized)packedStoreBridge.resume()
        if(::recoveryFiles.isInitialized)recoveryFiles.resume()
        if(::archiveHandoff.isInitialized)archiveHandoff.resume()
        if(::restoreFiles.isInitialized)restoreFiles.resume()
        if(::localRepair.isInitialized)localRepair.resume()
        if(::originalTargets.isInitialized)originalTargets.resume()
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if(::originalTargets.isInitialized&&originalTargets.activityResult(requestCode,resultCode,data))return
        if(::restoreFiles.isInitialized&&restoreFiles.activityResult(requestCode,resultCode,data))return
        if(::archiveHandoff.isInitialized&&archiveHandoff.activityResult(requestCode,resultCode,data))return
        if(::recoveryFiles.isInitialized&&recoveryFiles.activityResult(requestCode,resultCode,data))return
        if(::documentSources.isInitialized && documentSources.activityResult(requestCode,resultCode,data))return
        super.onActivityResult(requestCode,resultCode,data)
    }
    override fun onPause() {
        if(::packedStoreBridge.isInitialized)packedStoreBridge.pause()
        if(entryOnlySession) { super.onPause(); return }
        val sensitiveView = ::privateViews.isInitialized && privateViews.hasOwnedView()
        if(::originalTargets.isInitialized)originalTargets.pause()
        if(::localRepair.isInitialized)localRepair.pause()
        if(::restoreFiles.isInitialized)restoreFiles.pause()
        if(::archiveHandoff.isInitialized)archiveHandoff.pause()
        if(::recoveryFiles.isInitialized)recoveryFiles.pause()
        if(::archives.isInitialized)archives.pause()
        if(::privateViews.isInitialized)privateViews.revokeAll{}
        if(::documentSources.isInitialized)documentSources.pause()
        val session = current.get()
        val deviceUnlocked = (getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager)?.isDeviceLocked == false
        val idle = session != null && !session.cancelled.get() && !pending.get() &&
            !cancellationPending.get() && migration.get() == null && session.reader == null && session.writer == null && session.preservation?.hasCapability() != true &&
            !sensitiveView && (!::privateViews.isInitialized || !privateViews.hasOwnedView())
        foreground.set(false) // Deny EVERY read/write while the app is away.
        if(idle && deviceUnlocked && rootBridge.pauseIdleSession()) {
            val grace = ExperimentalIdleSessionGrace.begin(session!!, SystemClock.elapsedRealtime())
            clearIdleGrace()
            idleGrace = grace
            val expiry = Runnable {
                if(idleGrace === grace && grace.owns(current.get())) revokeSession()
            }
            idleExpiry = expiry
            main.postDelayed(expiry, ExperimentalIdleSessionGrace.GRACE_MILLIS)
        } else revokeSession()
        super.onPause()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (::reminderNotifications.isInitialized && reminderNotifications.onPermissionResult(requestCode)) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        if (::reminderNotifications.isInitialized) reminderNotifications.destroy()
        if (::devicePreferences.isInitialized) devicePreferences.destroy()
        clearIdleGrace()
        screenReceiver?.let { try { unregisterReceiver(it) } catch (_: IllegalArgumentException) {} }
        screenReceiver = null
        if(::indexBridge.isInitialized)indexBridge.destroy{}
        if(::packedStoreBridge.isInitialized)packedStoreBridge.destroy()
        if(::originalTargets.isInitialized)originalTargets.destroy()
        if(::shareTargets.isInitialized)shareTargets.destroy()
        if(::localRepair.isInitialized)localRepair.destroy()
        if(::restoreFiles.isInitialized)restoreFiles.destroy()
        if(::archiveHandoff.isInitialized)archiveHandoff.destroy()
        if(::recoveryFiles.isInitialized)recoveryFiles.destroy()
        if(::archives.isInitialized)archives.destroy()
        if(::privateViews.isInitialized)privateViews.destroy()
        if(::documentSources.isInitialized)documentSources.destroy()
        if (::rootBridge.isInitialized) rootBridge.destroy()
        if (::channel.isInitialized) channel.setMethodCallHandler(null)
        if (::io.isInitialized) io.post {
            try {
                val pair = migration.get()
                if(pair != null) { revokeMember(pair.source()); revokeMember(pair.target()); closePair(pair, closeSource = true) }
                else current.get()?.let { it.lease.requestCancellation(); it.lease.invalidateAndAwait(); closeSession(it) }
                for (id in fixtures.keys.toList()) if(!retainedFixtures.contains(id) && !preservationFixtures.contains(id)) cleanupFixture(id)
            } catch (_: Exception) { /* Preserve uncertain synthetic evidence. */ }
            finally { thread.quitSafely() }
        }
        super.onDestroy()
    }
}
