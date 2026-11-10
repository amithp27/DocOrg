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
 * Keys survive a session, but this instance's registry does not survive process death.
 */
class ExperimentalRootKeyBridge(private val activity: FlutterActivity, private val channel: MethodChannel) {
    companion object { private val instances = java.util.concurrent.atomic.AtomicInteger(0) }
    private data class Owned(val vault: ByteArray, val keyId: ByteArray, val alias: String, val backing: String)
    private class Pending(val result: MethodChannel.Result, val generation: Long, val input: ByteArray) {
        var signal: CancellationSignal? = null
        var owned: Owned? = null
        var creating = false
    }
    private val worker = Executors.newSingleThreadExecutor()
    private val owned = linkedMapOf<String, Owned>() // main-thread confined
    private var pending: Pending? = null
    private var generation = 0L
    private var destroyed = false
    private var resumed = false
    private val allowed: Int get() = BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
    init { instances.incrementAndGet(); channel.setMethodCallHandler(::handle) }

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
        KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(item.alias) }; true
    } catch (_: Exception) { false }
    private fun backing(key: SecretKey): String {
        val info = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore").getKeySpec(key, KeyInfo::class.java) as KeyInfo
        android.util.Log.i("DocSafeRootProbe", "POLICY auth=${info.isUserAuthenticationRequired} seconds=${info.userAuthenticationValidityDurationSeconds} hardwareAuth=${info.isUserAuthenticationRequirementEnforcedBySecureHardware} types=${info.userAuthenticationType}")
        ExperimentalLocalRootPolicy.requirePerOperation(info.isUserAuthenticationRequired,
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
        p.signal?.cancel(); p.input.fill(0)
        if (code == null) p.result.success(value) else p.result.error(code, "Synthetic root operation rejected", null)
    }
    private fun fail(p: Pending, code: String) {
        val item = p.owned
        // Never delete an existing key on unwrap failure. Only an unsuccessful
        // new-key creation may remove its own unpublished key.
        if (p.creating && item != null) {
            worker.execute {
                val removed = delete(item)
                activity.runOnUiThread {
                    if (removed) owned.remove(id(item.keyId))
                    finish(p, if (removed) code else "cleanup_failed")
                }
            }
        } else finish(p, code)
    }
    fun resume() { resumed = true }
    fun pause() { resumed = false; cancel() }
    fun cancel() {
        generation++
        val p = pending ?: return
        pending = null
        p.signal?.cancel(); p.input.fill(0)
        // Key generation can still be running; its callback owns cleanup.
        val item = p.owned
        if (p.creating && item != null) worker.execute {
            val removed = delete(item)
            activity.runOnUiThread { if (removed) owned.remove(id(item.keyId)) }
        }
        p.result.error("cancelled", "Synthetic root session revoked", null)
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
        val signal = CancellationSignal(); p.signal = signal
        BiometricPrompt.Builder(activity).setTitle(if (p.creating) "Protect test vault" else "Unlock test vault")
            .setSubtitle("DocSafe · generated data only").setAllowedAuthenticators(allowed).build()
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
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "cancel") { cancel(); result.success(null); return }
        if (Build.VERSION.SDK_INT < 30) { result.error("unsupported", "This probe requires Android 11+", null); return }
        if (destroyed || pending != null) { result.error("busy", "Root operation unavailable", null); return }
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
            if (owned.isEmpty()) { result.success(null); return }
            val p = Pending(result, generation, ByteArray(0)); pending = p
            val items = owned.values.toList()
            worker.execute {
                val removed = items.filter(::delete)
                activity.runOnUiThread {
                    for (item in removed) owned.remove(id(item.keyId))
                    finish(p, if (removed.size == items.size) null else "cleanup_failed")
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
                val alias = "docsafe.synthetic.root.${id(keyId)}"
                // Record ownership BEFORE generation, so every failure has a cleanup owner.
                val item = Owned(vault, keyId, alias, "pending")
                p.owned = item; owned[id(keyId)] = item
                worker.execute {
                    try {
                        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                        generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                            .setUserAuthenticationRequired(true).setUserAuthenticationParameters(0,
                                KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL).build())
                        val secret = generator.generateKey()
                        val secured = item.copy(backing = backing(secret))
                        requireUnauthenticatedDenial(secret, vault, keyId)
                        val cipher = ExperimentalLocalRootEnvelope.encryption(secret, vault, keyId)
                        activity.runOnUiThread {
                            if (!valid(p)) return@runOnUiThread
                            p.owned = secured; owned[id(keyId)] = secured
                            try { authenticate(p, cipher) { authorized ->
                                val envelope = ExperimentalLocalRootEnvelope.finishEncryption(authorized, p.input, vault, keyId)
                                finish(p, null, mapOf("envelope" to envelope, "backing" to secured.backing))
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
                                try { finish(p, null, root) } finally { root.fill(0) }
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
