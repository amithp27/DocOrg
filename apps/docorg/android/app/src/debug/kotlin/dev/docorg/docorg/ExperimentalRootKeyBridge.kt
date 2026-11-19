package dev.docorg.docorg

import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import dev.docorg.docorg.keys.ExperimentalLocalRootEnvelope
import dev.docorg.docorg.keys.ExperimentalLocalRootPolicy
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry
import dev.docorg.docorg.keys.ExperimentalRetainedWalletStateReader
import dev.docorg.docorg.keys.ExperimentalWalletSelectionJournal
import dev.docorg.docorg.keys.ExperimentalPendingWalletSelection
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import java.io.IOException
import java.nio.file.LinkOption
import java.nio.file.Files
import java.nio.file.Path
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory

/** Debug-only synthetic root custody. Own aliases only; no production vault use.
 * Transient aliases are instance-owned; retained enrollment bindings reload from
 * an app-private journal. No production custody or real intake admission.
 */
class ExperimentalRootKeyBridge(private val activity: FlutterActivity, private val channel: MethodChannel,
    private val invalidateStorage: (((Exception?) -> Unit) -> Unit) = { complete -> complete(null) }) {
    var entryOnlySession = false
    // The ordinary app NEVER enters this branch. Separate UID and Keystore only.
    private val isolatedWorkflowAuth = BuildConfig.DEBUG && BuildConfig.DOCSAFE_ISOLATED_TEST_AUTH &&
        activity.packageName == "dev.docorg.docorg.workflowtest"

    internal val isIsolatedWorkflowTest get() = isolatedWorkflowAuth
    private class SelectionOwner(val identity: Any) {
        var journal: ExperimentalWalletSelectionJournal? = null
        var pendingHint: ExperimentalPendingWalletSelection? = null
        var reader: ExperimentalRetainedWalletStateReader? = null
        var running = true
    }
    companion object {
        private val instances = java.util.concurrent.atomic.AtomicInteger(0)
        // A failed descriptor close survives Activity/root replacement. Never
        // overwrite it with a replacement writer or retain a whole Activity.
        private val selectionMonitor = Any()
        private var retainedSelection: SelectionOwner? = null
    }
    private val selectionIdentity = Any()
    private class EnrollmentAttempt(val registry: ExperimentalEnrollmentRegistry, val generation: Long,
        val record: ByteArray)
    private val enrollmentAttempts = java.util.concurrent.ConcurrentHashMap<String, EnrollmentAttempt>()
    private data class Owned(val vault: ByteArray, val keyId: ByteArray, val alias: String, val backing: String,
        val enrollment: String? = null, val registry: ExperimentalEnrollmentRegistry? = null,
        val reservation: ExperimentalEnrollmentRegistry.Reservation? = null,
        val authenticatedGeneration: Long? = null, val published: Boolean = false,
        val authenticatedAt: Long? = null)
    private class Pending(val result: MethodChannel.Result, val generation: Long, val input: ByteArray) {
        var signal: CancellationSignal? = null
        var owned: Owned? = null
        var creating = false
        var selectionExpected: ByteArray? = null
        @Volatile var selectionReply: ByteArray? = null
        val registry = java.util.concurrent.atomic.AtomicReference<ExperimentalEnrollmentRegistry?>()
    }
    private val worker = Executors.newSingleThreadExecutor()
    private val owned = java.util.concurrent.ConcurrentHashMap<String, Owned>()
    private var pending: Pending? = null
    @Volatile private var generation = 0L
    @Volatile private var destroyed = false
    @Volatile private var resumed = false
    private val allowed: Int get() = BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
    init {
        check(!BuildConfig.DOCSAFE_ISOLATED_TEST_AUTH || isolatedWorkflowAuth)
        instances.incrementAndGet(); channel.setMethodCallHandler(::handle)
    }

    private fun id(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it.toInt() and 255) }
    private fun bytes(call: MethodCall, field: String, length: Int): ByteArray {
        val value = call.argument<ByteArray>(field) ?: error("Missing bounded bytes")
        require(value.size == length)
        val copy = value.copyOf()
        if (field == "root") value.fill(0)
        return copy
    }
    private fun key(alias: String): SecretKey = KeyStore.getInstance("AndroidKeyStore").run {
        load(null); getKey(alias, null) as? SecretKey ?: error("Key unavailable; recovery required")
    }
    private fun delete(item: Owned): Boolean = try {
        // Durable enrollment keys are NEVER removed by session/test cleanup.
        if (item.enrollment != null) { item.registry?.close(); true }
        else { KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(item.alias) }; true }
    } catch (_: Exception) { false }
    private fun releasePending(p: Pending, item: Owned): Boolean = try {
        p.registry.get()?.close()
        delete(item)
    } catch (_: Exception) { false }
    private fun syncDirectory(path: Path) { FileChannel.open(path, StandardOpenOption.READ).use { it.force(true) } }
    private fun enrollmentRoot(fixture: String): Path {
        check(fixture.matches(Regex("[0-9a-f]{32}")))
        return activity.noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-enrollment-proof-$fixture")
    }
    /** Native session gate only; shared core must authenticate record/store binding. */
    fun authorizeStore(enrollment: String, storeId: ByteArray, create: Boolean): Long {
        check(!destroyed && resumed && storeId.size==16)
        val item=owned.values.singleOrNull { it.enrollment==enrollment } ?: error("Enrollment not loaded")
        check(item.authenticatedGeneration==generation)
        check(item.reservation!=null && java.security.MessageDigest.isEqual(item.reservation.storeId(),storeId))
        if(create) check(!item.published && item.registry!=null) else check(item.published)
        return generation
    }
    fun acceptsStore(enrollment: String, storeId: ByteArray, expectedGeneration: Long): Boolean {
        if(destroyed || !resumed || generation!=expectedGeneration) return false
        val item=owned.values.singleOrNull { it.enrollment==enrollment } ?: return false
        return item.authenticatedGeneration==expectedGeneration && item.reservation!=null &&
            java.security.MessageDigest.isEqual(item.reservation.storeId(),storeId)
    }
    fun freshPresenceMillis(enrollment:String,storeId:ByteArray,expectedGeneration:Long):Long {
        check(acceptsStore(enrollment,storeId,expectedGeneration))
        if(entryOnlySession) return 30000L
        val item=owned.values.single { it.enrollment==enrollment }
        val at=item.authenticatedAt ?: error("Fresh presence required")
        val age=android.os.SystemClock.elapsedRealtime()-at
        check(age in 0 until 30000) { "Fresh presence expired" }
        return 30000-age
    }
    private fun uuidBytes() = UUID.randomUUID().let {
        java.nio.ByteBuffer.allocate(16).putLong(it.mostSignificantBits).putLong(it.leastSignificantBits).array()
    }
    private fun backing(key: SecretKey): String {
        val info = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore").getKeySpec(key, KeyInfo::class.java) as KeyInfo
        android.util.Log.i("DocSafeRootProbe", "POLICY auth=${info.isUserAuthenticationRequired} seconds=${info.userAuthenticationValidityDurationSeconds} hardwareAuth=${info.isUserAuthenticationRequirementEnforcedBySecureHardware} types=${info.userAuthenticationType}")
        if (isolatedWorkflowAuth) check(!info.isUserAuthenticationRequired)
        else ExperimentalLocalRootPolicy.requirePerOperation(info.isUserAuthenticationRequired,
            info.userAuthenticationValidityDurationSeconds,
            info.isUserAuthenticationRequirementEnforcedBySecureHardware, info.userAuthenticationType)
        @Suppress("DEPRECATION")
        return if (Build.VERSION.SDK_INT >= 31) when(info.securityLevel) {
            KeyProperties.SECURITY_LEVEL_STRONGBOX -> "StrongBox"
            KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT -> "TEE"
            else -> error("Hardware backing required by this probe")
        } else if (info.isInsideSecureHardware) "hardware" else error("Hardware backing required by this probe")
    }
    private fun requireUnauthenticatedDenial(key: SecretKey, vault: ByteArray, keyId: ByteArray) {
        if (isolatedWorkflowAuth) return // No genuine-auth acceptance in this test UID.
        try {
            val cipher = ExperimentalLocalRootEnvelope.encryption(key, vault, keyId)
            ExperimentalLocalRootEnvelope.finishEncryption(cipher, ByteArray(32), vault, keyId)
        } catch (error: Exception) {
            var cause: Throwable? = error
            while (cause != null) {
                if (cause is android.security.keystore.UserNotAuthenticatedException) return
                if (Build.VERSION.SDK_INT >= 33 && cause is android.security.KeyStoreException && cause.requiresUserAuthentication()) return
                cause = cause.cause
            }
            throw IllegalStateException("Authentication denial not established")
        }
        error("Unauthenticated operation unexpectedly succeeded")
    }
    private fun valid(p: Pending) = !destroyed && pending === p && p.generation == generation
    private fun finish(p: Pending, code: String?, value: Any? = null) {
        if (!valid(p)) return
        pending = null
        p.signal?.cancel(); p.input.fill(0); p.selectionExpected?.fill(0)
        if (code == null) p.result.success(value) else p.result.error(code, "Synthetic root operation rejected", null)
    }
    private fun fail(p: Pending, code: String) {
        val item = p.owned
        // Never delete an existing key on unwrap failure. Only an unsuccessful
        // new-key creation may remove its own unpublished key.
        if (p.creating && item != null) {
            worker.execute {
                val removed = releasePending(p,item)
                activity.runOnUiThread {
                    if (removed) owned.remove(id(item.keyId))
                    finish(p, if (removed) code else "cleanup_failed")
                }
            }
        } else finish(p, code)
    }
    fun resume() { resumed = true }
    /** Retain only an already-idle session. Pending authentication is revoked. */
    fun pauseIdleSession(): Boolean {
        if(destroyed || pending != null || !resumed) return false
        resumed = false
        return true
    }
    fun pause() { resumed = false; cancel() }
    fun cancel(complete: ((Exception?) -> Unit)? = null) {
        val selection = selectionForJoin()
        generation++
        val p = pending
        pending = null
        if(p!=null) {
            p.signal?.cancel()
            synchronized(p) { p.input.fill(0); p.selectionExpected?.fill(0) }
            p.selectionReply?.fill(0)
            val item=p.owned
            if(p.creating && item!=null) worker.execute {
                val removed=releasePending(p,item)
                activity.runOnUiThread { if(removed) owned.remove(id(item.keyId)) }
            }
            p.result.error("cancelled", "Synthetic root session revoked", null)
        }
        // Acknowledgment joins BOTH journal work and enrolled-store publication.
        // Invalidation itself happens immediately, before either worker queue.
        var rootDone=false;var storageDone=false;var failure:Exception?=null
        fun joined(){if(rootDone && storageDone)complete?.invoke(failure)}
        invalidateStorage { error -> storageDone=true;if(error!=null)failure=error;joined() }
        if(worker.isShutdown) { rootDone=true;failure=java.io.IOException("Root worker unavailable");joined() }
        else worker.execute {
            val selectionError = retrySelectionClose(selection)
            activity.runOnUiThread {
                if(selectionError != null && failure == null) failure = selectionError
                rootDone=true;joined()
            }
        }
    }
    fun destroy() {
        if (destroyed) return
        instances.decrementAndGet()
        cancel(); destroyed = true; channel.setMethodCallHandler(null)
        val items = owned.values.toList()
        worker.execute { for (item in items) delete(item) }
        worker.shutdown()
    }
    private fun authenticate(p: Pending, cipher: Cipher, complete: (Cipher) -> Unit) {
        if (!valid(p)) return
        if (isolatedWorkflowAuth) {
            try { complete(cipher) } catch (_: Exception) { fail(p, "authentication_failed") }
            return
        }
        val signal = CancellationSignal(); p.signal = signal
        BiometricPrompt.Builder(activity).setTitle(docSafeInterfaceText(activity, if (p.creating) R.string.docsafe_vault_protect else R.string.docsafe_vault_unlock))
            .setSubtitle(docSafeInterfaceText(activity, R.string.docsafe_vault_subtitle)).setAllowedAuthenticators(allowed).build()
            .authenticate(BiometricPrompt.CryptoObject(cipher), signal, activity.mainExecutor,
                object: BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (!valid(p)) return
                        val authorized = result.cryptoObject?.cipher
                        if (authorized !== cipher) { fail(p, "authentication_failed"); return }
                        // main-thread validity is checked before actual key use and publication.
                        try { complete(authorized) } catch (_: Exception) { fail(p, "authentication_failed") }
                    }
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        if (valid(p)) fail(p, "authentication_cancelled")
                    }
                })
    }
    private fun selectionForJoin(): SelectionOwner? = synchronized(selectionMonitor) {
        retainedSelection?.takeIf { it.identity === selectionIdentity || !it.running }
    }
    /** Retry only the captured exact owner, and only after its IO stopped. A new
     * owner admitted after a previous successful close must never be affected. */
    private fun retrySelectionClose(selected: SelectionOwner?): Exception? {
        if(selected == null) return null
        synchronized(selectionMonitor) {
            if(retainedSelection !== selected) return null
            if(selected.running) return IOException("Selection IO still active")
            selected.running = true
        }
        return finishSelection(selected)
    }
    private fun finishSelection(selected: SelectionOwner): Exception? {
        var failure: Exception? = null
        try {
            selected.reader?.close()
            selected.reader = null
            selected.journal?.close()
            selected.journal = null // Release only after successful descriptor close.
            selected.pendingHint?.close()
            selected.pendingHint = null
        } catch(error: Exception) { failure = error }
        synchronized(selectionMonitor) {
            selected.running = false
            if(failure == null && retainedSelection === selected) retainedSelection = null
        }
        return failure
    }
    private fun reserveSelection(): SelectionOwner? = synchronized(selectionMonitor) {
        if(retainedSelection != null) null
        else SelectionOwner(selectionIdentity).also { retainedSelection = it }
    }
    private fun checkSelection(p: Pending) {
        check(!destroyed && resumed && generation == p.generation) { "Selection session revoked" }
    }
    /** Fixed app-private namespace only; read never creates a missing directory. */
    private fun openSelection(selected: SelectionOwner, create: Boolean): ExperimentalWalletSelectionJournal? {
        val root = activity.noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-wallet-selection")
        if(!Files.exists(root, LinkOption.NOFOLLOW_LINKS)) {
            if(!create) return null
            Files.createDirectory(root) // Never overwrite/reuse another path type.
            syncDirectory(root.parent)
        }
        check(Files.isDirectory(root, LinkOption.NOFOLLOW_LINKS) && root == root.toRealPath())
        val journal = ExperimentalWalletSelectionJournal.open(root, ::syncDirectory)
        selected.journal = journal // Before the first read/publication boundary.
        return journal
    }
    /** Native syntax/authenticated-enrollment admission only. Returned bytes and
     * supplied MAC remain untrusted: Dart must authenticate selection, target
     * enrollment and complete wallet head before making any adoption decision. */
    private fun selection(call: MethodCall, result: MethodChannel.Result, publish: Boolean) {
        val next: ByteArray
        val expected: ByteArray?
        val targetLocator: String?
        val targetStore: ByteArray?
        val targetVault: ByteArray?
        try {
            check(resumed)
            if(publish) {
                val arguments = call.arguments as? Map<*, *> ?: error("Selection arguments required")
                check(arguments.containsKey("expected"))
                next = bytes(call, "next", ExperimentalWalletSelectionJournal.RECORD_BYTES)
                expected = if(arguments["expected"] == null) null
                    else bytes(call, "expected", ExperimentalWalletSelectionJournal.RECORD_BYTES)
                ExperimentalWalletSelectionJournal.validate(next)
                expected?.let { ExperimentalWalletSelectionJournal.validate(it) }
                targetLocator = id(next.copyOfRange(68, 84))
                targetStore = next.copyOfRange(100, 116)
                targetVault = next.copyOfRange(84, 100)
                authorizeStore(targetLocator, targetStore, false) // PUBLISHED target only.
                val target = owned.values.single { it.enrollment == targetLocator }
                check(java.security.MessageDigest.isEqual(target.vault, targetVault))
            } else {
                next = ByteArray(0); expected = null
                targetLocator = null; targetStore = null; targetVault = null
            }
        } catch(_: ExperimentalWalletSelectionJournal.UnsupportedFormat) {
            result.error("selection_format_unsupported", "Unsupported selection; preserve existing wallets", null)
            return
        } catch(_: Exception) {
            result.error("selection_invalid_request", "Selection request rejected", null)
            return
        }
        val selected = reserveSelection()
        if(selected == null) {
            next.fill(0); expected?.fill(0)
            result.error("selection_cleanup_pending", "Selection ownership remains retained", null)
            return
        }
        val p = Pending(result, generation, next)
        p.selectionExpected = expected
        pending = p // Both root request and journal slot registered BEFORE worker IO.
        worker.execute {
            // Cancellation wipes pending transfers, never buffers already being
            // validated/published by this worker. Clone atomically with revocation
            // wiping, then recheck generation before any journal IO.
            val (workerNext, workerExpected) = synchronized(p) {
                Pair(p.input.copyOf(), p.selectionExpected?.copyOf())
            }
            var value: ByteArray? = null
            var failure: Exception? = null
            try {
                checkSelection(p)
                val journal = openSelection(selected, publish)
                checkSelection(p)
                if(publish) {
                    val active = ExperimentalStorageCoordinator.ActiveSession { checkSelection(p) }
                    val target = ExperimentalStorageCoordinator.ActiveSession {
                        checkSelection(p)
                        check(authorizeStore(targetLocator!!, targetStore!!, false) == p.generation)
                        val item = owned.values.single { it.enrollment == targetLocator }
                        check(java.security.MessageDigest.isEqual(item.vault, targetVault!!))
                    }
                    journal!!.publish(workerExpected, workerNext, active, target, {})
                } else {
                    value = journal?.load()
                    p.selectionReply = value
                }
                checkSelection(p)
            } catch(error: Exception) { failure = error }
            workerNext.fill(0); workerExpected?.fill(0)
            val cleanup = finishSelection(selected)
            if(cleanup != null) failure = cleanup // Exact journal stays retained.
            val error = failure
            activity.runOnUiThread {
                try {
                    if(error == null) finish(p, null, value?.copyOf())
                    else finish(p, if(cleanup != null) "selection_cleanup_pending"
                        else if(error is ExperimentalWalletSelectionJournal.UnsupportedFormat) "selection_format_unsupported"
                        else if(publish) "selection_uncertain" else "selection_unavailable")
                } finally {
                    value?.fill(0); p.selectionReply = null
                    p.input.fill(0); p.selectionExpected?.fill(0)
                }
            }
        }
    }
    /** Untrusted cold metadata only. WRITE requires this exact fresh unpublished
     * reservation; CLEAR affects only exact hint bytes, never a wallet/enrollment. */
    private fun pendingSelection(call: MethodCall, result: MethodChannel.Result) {
        val writing = call.method == "stagePendingWalletSelection"
        val clearing = call.method == "clearPendingWalletSelection"
        var next = ByteArray(0)
        var expected: ByteArray? = null
        var record: ByteArray? = null
        var target: Owned? = null
        try {
            if(writing) {
                check(resumed)
                val args = call.arguments as? Map<*, *> ?: error("Pending arguments")
                require(args.containsKey("expected") && args["expected"] == null)
                next = bytes(call,"next",ExperimentalPendingWalletSelection.RECORD_BYTES)
                record = bytes(call,"record",223)
                ExperimentalPendingWalletSelection.validate(next)
                val locator = ExperimentalPendingWalletSelection.locator(next)
                val store = ExperimentalPendingWalletSelection.store(next)
                authorizeStore(locator,store,true)
                val item = owned.values.single { it.enrollment == locator }
                check(!item.published && item.registry != null && item.reservation != null &&
                    !enrollmentAttempts.containsKey(id(item.keyId)))
                ExperimentalPendingWalletSelection.verifyRecord(next,record,
                    item.reservation.enrollmentId(),item.vault,item.keyId)
                target = item
            } else if(clearing) {
                expected = bytes(call,"expected",ExperimentalPendingWalletSelection.RECORD_BYTES)
                ExperimentalPendingWalletSelection.validate(expected)
            }
        } catch(_: ExperimentalPendingWalletSelection.UnsupportedFormat) {
            next.fill(0); expected?.fill(0); record?.fill(0)
            result.error("pending_selection_format_unsupported","Preserve pending wallet review",null); return
        } catch(_: Exception) {
            next.fill(0); expected?.fill(0); record?.fill(0)
            result.error("pending_selection_invalid_request","Pending wallet request rejected",null); return
        }
        val selected = reserveSelection()
        if(selected == null) {
            next.fill(0); expected?.fill(0); record?.fill(0)
            result.error("selection_cleanup_pending","Metadata owner retained",null); return
        }
        val p = Pending(result,generation,next); p.selectionExpected = expected
        pending = p // Before all journal IO and root cancellation.
        val targetRecord = record
        val targetItem = target
        worker.execute {
            val (proposed,prior) = synchronized(p) { Pair(p.input.copyOf(),p.selectionExpected?.copyOf()) }
            var value: ByteArray? = null; var failure: Exception? = null
            fun current() { check(!destroyed && generation == p.generation) { "Pending metadata revoked" } }
            try {
                current()
                val root = activity.noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-pending-wallet-selection")
                var journal: ExperimentalPendingWalletSelection? = null
                if(Files.exists(root,LinkOption.NOFOLLOW_LINKS) || writing) {
                    if(!Files.exists(root,LinkOption.NOFOLLOW_LINKS)) { Files.createDirectory(root); syncDirectory(root.parent) }
                    check(Files.isDirectory(root,LinkOption.NOFOLLOW_LINKS) && root == root.toRealPath())
                    journal = ExperimentalPendingWalletSelection.open(root,::syncDirectory)
                    selected.pendingHint = journal
                }
                val active = ExperimentalStorageCoordinator.ActiveSession { current() }
                when {
                    writing -> {
                        val item = checkNotNull(targetItem)
                        val verify = ExperimentalStorageCoordinator.ActiveSession {
                            current(); check(resumed)
                            val locator = ExperimentalPendingWalletSelection.locator(proposed)
                            check(owned[id(item.keyId)] === item && !item.published &&
                                authorizeStore(locator,ExperimentalPendingWalletSelection.store(proposed),true) == p.generation &&
                                !enrollmentAttempts.containsKey(id(item.keyId)))
                            val reservation = checkNotNull(item.reservation)
                            val state = item.registry!!.load()
                            check(state.record() == null && state.generationStarted &&
                                state.reservation.enrollmentId().contentEquals(reservation.enrollmentId()) &&
                                state.reservation.storeId().contentEquals(reservation.storeId()) &&
                                state.reservation.vaultId().contentEquals(item.vault) &&
                                state.reservation.keyId().contentEquals(item.keyId))
                            ExperimentalPendingWalletSelection.verifyRecord(proposed,checkNotNull(targetRecord),
                                reservation.enrollmentId(),item.vault,item.keyId)
                        }
                        journal!!.stage(null,proposed,active,verify,{})
                    }
                    clearing -> { checkNotNull(journal).clear(checkNotNull(prior),active,{}) }
                    else -> { value = journal?.load(); p.selectionReply = value }
                }
                current()
            } catch(error: Exception) { failure = error }
            proposed.fill(0); prior?.fill(0); targetRecord?.fill(0)
            val cleanup = finishSelection(selected)
            val error = cleanup ?: failure
            activity.runOnUiThread {
                try {
                    if(error == null) finish(p,null,value?.copyOf())
                    else finish(p,if(cleanup != null) "selection_cleanup_pending"
                        else if(error is ExperimentalPendingWalletSelection.UnsupportedFormat) "pending_selection_format_unsupported"
                        else if(writing || clearing) "pending_selection_uncertain" else "pending_selection_unavailable")
                } finally { value?.fill(0); p.selectionReply = null; p.input.fill(0); p.selectionExpected?.fill(0) }
            }
        }
    }

    /** Selection cleanup only, including a failed owner from a replaced Activity.
     * Never change this bridge's pending authentication, generation or stores. */
    private fun retryWalletSelectionCleanup(result: MethodChannel.Result) {
        val selected: SelectionOwner?
        synchronized(selectionMonitor) {
            selected = retainedSelection
            if(selected?.running == true) {
                result.error("selection_cleanup_pending", "Selection IO is still active", null)
                return
            }
        }
        if(selected == null) { result.success(null); return }
        if(destroyed || worker.isShutdown) {
            result.error("selection_cleanup_pending", "Selection cleanup needs a live bridge", null)
            return
        }
        // Capture exact identity now. A newer slot admitted before this worker
        // runs is never closed by this old request/callback.
        worker.execute {
            val error = retrySelectionClose(selected)
            activity.runOnUiThread {
                if(error == null) result.success(null)
                else result.error("selection_cleanup_pending", "Selection close remains retained", null)
            }
        }
    }
    /** Metadata only: no key access, authentication, publication or adoption. */
    private fun readRetainedWalletState(call: MethodCall, result: MethodChannel.Result) {
        val locator = call.argument<String>("enrollment")
        val store = try { bytes(call, "store", 16) } catch(_: Exception) { null }
        if(locator == null || !locator.matches(Regex("[0-9a-f]{32}")) || locator.all { it == '0' } ||
            store == null || store.all { it == 0.toByte() } || !resumed) {
            result.error("invalid_request", "Invalid retained wallet identity", null); return
        }
        val selected = reserveSelection()
        if(selected == null) { result.error("selection_cleanup_pending", "Metadata owner retained", null); return }
        val p = Pending(result, generation, ByteArray(0)); pending = p
        worker.execute {
            var state: ExperimentalRetainedWalletStateReader.UntrustedState? = null
            var failure: Exception? = null
            try {
                checkSelection(p)
                val reader = ExperimentalRetainedWalletStateReader(activity.noBackupFilesDir.canonicalFile.toPath(),
                    locator.chunked(2).map { it.toInt(16).toByte() }.toByteArray(), store, ::syncDirectory)
                selected.reader = reader // Register before any reader IO.
                val item = owned.values.singleOrNull { it.enrollment == locator }
                val borrowed = item?.registry
                if(borrowed != null) {
                    val candidate = item ?: error("Borrowed enrollment missing")
                    check(candidate.reservation != null &&
                        java.security.MessageDigest.isEqual(candidate.reservation.storeId(), store))
                }
                state = reader.read(borrowed, ExperimentalStorageCoordinator.ActiveSession { checkSelection(p) })
                checkSelection(p)
            } catch(error: Exception) { failure = error }
            val cleanup = finishSelection(selected)
            activity.runOnUiThread {
                if(cleanup != null) finish(p, "selection_cleanup_pending")
                else if(failure != null) finish(p, "retained_state_unavailable")
                else finish(p, null, mapOf("record" to state!!.record(), "head" to state!!.head()))
            }
        }
    }
    private fun checkEnrollmentAttempt(item: Owned, attempt: EnrollmentAttempt) {
        check(!destroyed && resumed && generation == attempt.generation)
        val current = owned[id(item.keyId)] ?: error("Enrollment owner missing")
        check(current.registry === attempt.registry && current.authenticatedGeneration == generation &&
            item.authenticatedGeneration == generation && enrollmentAttempts[id(item.keyId)] === attempt)
    }
    private fun reconcileEnrollmentPublication(call: MethodCall, result: MethodChannel.Result) {
        val item = owned.values.singleOrNull { it.enrollment == call.argument<String>("enrollment") }
        val attempt = item?.let { enrollmentAttempts[id(it.keyId)] }
        val expected = try { bytes(call, "expected", 223) } catch(_: Exception) { null }
        try {
            check(item != null && attempt != null && expected != null &&
                java.security.MessageDigest.isEqual(expected, attempt.record))
            checkEnrollmentAttempt(item, attempt)
        } catch(_: Exception) { result.error("enrollment_unavailable", "No exact live enrollment attempt", null); return }
        val candidate = item!!; val original = attempt!!; val exact = expected!!
        val p = Pending(result, generation, ByteArray(0)); pending = p
        worker.execute {
            try {
                checkEnrollmentAttempt(candidate, original)
                original.registry.checkDirectory(enrollmentRoot(candidate.enrollment!!))
                val actual = original.registry.load().record()
                checkEnrollmentAttempt(candidate, original)
                check(actual == null || java.security.MessageDigest.isEqual(actual, exact))
                activity.runOnUiThread {
                    try {
                        checkEnrollmentAttempt(candidate, original)
                        if(actual != null) owned[id(candidate.keyId)] = candidate.copy(published = true)
                        finish(p, null, actual != null)
                    } catch(_: Exception) { finish(p, "enrollment_uncertain") }
                }
            } catch(_: Exception) { activity.runOnUiThread { finish(p, "enrollment_uncertain") } }
        }
    }
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if(call.method == "retryWalletSelectionCleanup") {
            retryWalletSelectionCleanup(result)
            return
        }
        if (call.method == "cancel") {
            cancel { error -> if(error==null)result.success(null) else result.error("cleanup_failed","Root cancellation barrier failed",null) }
            return
        }
        if (Build.VERSION.SDK_INT < 30) { result.error("unsupported", "This probe requires Android 11+", null); return }
        if (destroyed || pending != null) { result.error("busy", "Root operation unavailable", null); return }
        if(call.method in listOf("readPendingWalletSelection","stagePendingWalletSelection","clearPendingWalletSelection")) {
            pendingSelection(call,result); return
        }
        if(call.method == "readRetainedWalletState") { readRetainedWalletState(call, result); return }
        if(call.method == "reconcileEnrollmentPublication") { reconcileEnrollmentPublication(call, result); return }
        if(call.method == "readWalletSelection" || call.method == "publishWalletSelection") {
            selection(call, result, call.method == "publishWalletSelection")
            return
        }
        if (call.method == "listEnrollments") {
            val p = Pending(result,generation,ByteArray(0)); pending=p
            worker.execute {
                try {
                    val selected = ExperimentalEnrollmentRegistry.discoverExisting(activity.noBackupFilesDir.canonicalFile.toPath())
                    activity.runOnUiThread { finish(p,null,selected) }
                } catch (_: ExperimentalEnrollmentRegistry.UnsupportedFormat) {
                    activity.runOnUiThread { finish(p,"storage_format_unsupported") }
                } catch (_: Exception) { activity.runOnUiThread { finish(p,"enrollment_unavailable") } }
            }
            return
        }
        if (call.method == "loadEnrollment") {
            val fixture=call.argument<String>("enrollment")
            if (fixture==null || !fixture.matches(Regex("[0-9a-f]{32}")) || owned.size >= 4) { result.error("invalid_request","Invalid enrollment locator",null);return }
            if(owned.values.any { it.enrollment == fixture && it.registry != null }) {
                result.error("enrollment_unavailable", "Live enrollment retained; reconcile exact attempt", null); return
            }
            val p=Pending(result,generation,ByteArray(0));pending=p
            worker.execute {
                try {
                    val state=ExperimentalEnrollmentRegistry.open(enrollmentRoot(fixture),::syncDirectory).use { it.load() }
                    val record=state.record() ?: error("Incomplete enrollment; recovery required")
                    val reservation=state.reservation
                    val secret=key(reservation.alias()) // Never generate/recreate a missing key.
                    val security=backing(secret)
                    requireUnauthenticatedDenial(secret,reservation.vaultId(),reservation.keyId())
                    val item=Owned(reservation.vaultId(),reservation.keyId(),reservation.alias(),security,fixture,null,reservation,published=true)
                    activity.runOnUiThread {
                        if (!valid(p)) return@runOnUiThread
                        owned[id(item.keyId)]=item
                        finish(p,null,mapOf("record" to record,"store" to reservation.storeId(),"backing" to security))
                    }
                } catch (_: ExperimentalEnrollmentRegistry.UnsupportedFormat) {
                    activity.runOnUiThread { finish(p,"storage_format_unsupported") }
                } catch (_: Exception) { activity.runOnUiThread { finish(p,"enrollment_recovery_required") } }
            }
            return
        }
        if (call.method == "publishEnrollment") {
            val item=owned.values.singleOrNull { it.enrollment==call.argument<String>("enrollment") }
            if(item?.registry == null || item.authenticatedGeneration != generation || !resumed ||
                enrollmentAttempts.containsKey(id(item.keyId))) {
                result.error("enrollment_unavailable", "No fresh authenticated enrollment permit", null); return
            }
            val record=try { bytes(call,"record",223) } catch (_:Exception) { result.error("invalid_request","Invalid enrollment record",null);return }
            val attempt=EnrollmentAttempt(item.registry, generation, record.copyOf())
            enrollmentAttempts[id(item.keyId)]=attempt // Separate immutable intent BEFORE any publication IO.
            val p=Pending(result,generation,record);pending=p
            worker.execute {
                val workerRecord=attempt.record.copyOf() // Cancellation never mutates publication bytes.
                try {
                    checkEnrollmentAttempt(item, attempt)
                    val active=ExperimentalStorageCoordinator.ActiveSession { checkEnrollmentAttempt(item, attempt) }
                    item.registry.publish(workerRecord,active,{})
                    activity.runOnUiThread {
                        try {
                            checkEnrollmentAttempt(item, attempt)
                            if(valid(p)) owned[id(item.keyId)]=item.copy(published=true)
                            finish(p,null)
                        } catch(_:Exception) { finish(p,"enrollment_uncertain") }
                    }
                } catch (_:Exception) { activity.runOnUiThread { finish(p,"enrollment_uncertain") } }
                finally { workerRecord.fill(0) }
            }
            return
        }
        if (call.method == "repairSyntheticOrphans") {
            // Explicit debug repair after a force-stop, never automatic vault GC.
            if (instances.get() != 1 || owned.isNotEmpty()) { result.error("busy", "Synthetic ownership is not exclusive", null); return }
            val p = Pending(result, generation, ByteArray(0)); pending = p
            worker.execute {
                var removed = 0
                var failure = false
                try {
                    val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                    val aliases = store.aliases()
                    val selected = mutableListOf<String>()
                    var scanned = 0
                    while (aliases.hasMoreElements()) {
                        check(++scanned <= 512)
                        val alias = aliases.nextElement()
                        if (ExperimentalLocalRootPolicy.isSyntheticRootAlias(alias)) selected.add(alias)
                        check(selected.size <= 32)
                    }
                    // Complete bounded scan before deleting any selected test key.
                    for (alias in selected) { store.deleteEntry(alias); removed++ }
                } catch (_: Exception) { failure = true }
                activity.runOnUiThread {
                    android.util.Log.i("DocSafeRootProbe", "SYNTHETIC_REPAIR removed=$removed failed=$failure")
                    finish(p, if (failure) "cleanup_failed" else null, removed)
                }
            }
            return
        }
        if (call.method == "cleanup") {
            val selection = selectionForJoin()
            if (owned.isEmpty() && selection == null) { result.success(null); return }
            val p = Pending(result, generation, ByteArray(0)); pending = p
            val items = owned.values.toList()
            worker.execute {
                val selectionError = retrySelectionClose(selection)
                val removed = items.filter(::delete)
                activity.runOnUiThread {
                    for (item in removed) owned.remove(id(item.keyId))
                    finish(p, if (selectionError == null && removed.size == items.size) null else "cleanup_failed")
                }
            }
            return
        }
        if (call.method !in setOf("wrap", "unwrap")) { result.notImplemented(); return }
        try {
            check(resumed)
            check(activity.getSystemService(KeyguardManager::class.java).isDeviceSecure)
            check(activity.getSystemService(BiometricManager::class.java).canAuthenticate(allowed) == BiometricManager.BIOMETRIC_SUCCESS)
            val vault = bytes(call, "vault", 16)
            check(vault.any { it.toInt() != 0 })
            val input = bytes(call, if (call.method == "wrap") "root" else "envelope", if (call.method == "wrap") 32 else 100)
            val p = Pending(result, generation, input); pending = p
            if (call.method == "wrap") {
                check(owned.size < 4)
                p.creating = true
                val uuid = UUID.randomUUID()
                val keyId = java.nio.ByteBuffer.allocate(16).putLong(uuid.mostSignificantBits).putLong(uuid.leastSignificantBits).array()
                val persistent = call.argument<Boolean>("enroll") == true
                val enrollmentId=if(persistent) uuidBytes() else null
                val storeId=if(persistent) uuidBytes() else null
                val fixture=enrollmentId?.let(::id)
                val alias = if(persistent) "docsafe.synthetic.enrolled.${id(keyId)}" else "docsafe.synthetic.root.${id(keyId)}"
                // Record ownership BEFORE generation; durable keys are retained on failure.
                val item = Owned(vault, keyId, alias, "pending",fixture)
                p.owned = item; owned[id(keyId)] = item
                worker.execute {
                    try {
                        var reservation: ExperimentalEnrollmentRegistry.Reservation?=null
                        var registry: ExperimentalEnrollmentRegistry?=null
                        if(fixture!=null) {
                            var scanned=0;var enrollments=0
                            Files.newDirectoryStream(activity.noBackupFilesDir.canonicalFile.toPath()).use { entries ->
                                for(path in entries) {
                                    check(++scanned<=512)
                                    if(path.fileName.toString().matches(Regex("docsafe-enrollment-proof-[0-9a-f]{32}"))) enrollments++
                                }
                            }
                            check(enrollments<16) { "Retained enrollment limit; explicit recovery required" }
                            val path=Files.createDirectory(enrollmentRoot(fixture))
                            syncDirectory(path.parent)
                            registry=ExperimentalEnrollmentRegistry.open(path,::syncDirectory)
                            p.registry.set(registry)
                            reservation=registry.reserve(enrollmentId!!,vault,keyId,storeId!!,{})
                            check(registry.claimKeyCreation(reservation,{})==alias)
                            val existing=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                            check(!existing.containsAlias(alias)) { "Existing key; preserve and recover" }
                        }
                        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                        val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        if (isolatedWorkflowAuth) spec.setUserAuthenticationRequired(false)
                        else spec.setUserAuthenticationRequired(true).setUserAuthenticationParameters(0,
                            KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL)
                        generator.init(spec.build())
                        val secret = generator.generateKey()
                        val secured = item.copy(backing = backing(secret),registry=registry,reservation=reservation)
                        requireUnauthenticatedDenial(secret, vault, keyId)
                        val cipher = ExperimentalLocalRootEnvelope.encryption(secret, vault, keyId)
                        activity.runOnUiThread {
                            if (!valid(p)) return@runOnUiThread
                            p.owned = secured; owned[id(keyId)] = secured
                            try { authenticate(p, cipher) { authorized ->
                                val envelope = ExperimentalLocalRootEnvelope.finishEncryption(authorized, p.input, vault, keyId)
                                if(secured.enrollment!=null) owned[id(keyId)]=secured.copy(authenticatedGeneration=generation,authenticatedAt=android.os.SystemClock.elapsedRealtime())
                                finish(p, null, mapOf("envelope" to envelope, "backing" to secured.backing,
                                    "enrollment" to fixture, "store" to storeId))
                            } } catch (_: Exception) { fail(p, "authentication_failed") }
                        }
                    } catch (error: Exception) {
                        android.util.Log.i("DocSafeRootProbe", "KEY_SETUP_FAILED_${error.javaClass.simpleName}")
                        activity.runOnUiThread { if (valid(p)) fail(p, "key_unavailable") }
                    }
                }
            } else {
                val keyId = input.copyOfRange(24,40)
                val item = owned[id(keyId)] ?: error("Unknown owned key")
                check(java.security.MessageDigest.isEqual(item.vault, vault))
                p.owned = item
                worker.execute {
                    try {
                        val cipher = ExperimentalLocalRootEnvelope.decryption(key(item.alias), input, vault, item.keyId)
                        activity.runOnUiThread {
                            if (!valid(p)) return@runOnUiThread
                            try { authenticate(p, cipher) { authorized ->
                                val root = ExperimentalLocalRootEnvelope.finishDecryption(authorized, p.input, vault, item.keyId)
                                try {
                                    if(item.enrollment!=null) owned[id(item.keyId)]=item.copy(authenticatedGeneration=generation,authenticatedAt=android.os.SystemClock.elapsedRealtime())
                                    finish(p, null, root)
                                } finally { root.fill(0) }
                            } } catch (_: Exception) { fail(p, "authentication_failed") }
                        }
                    } catch (_: Exception) { activity.runOnUiThread { fail(p, "key_unavailable") } }
                }
            }
        } catch (_: Exception) {
            val p = pending
            if (p != null) fail(p, "invalid_request") else result.error("invalid_request", "Synthetic root request rejected", null)
        }
    }
}
