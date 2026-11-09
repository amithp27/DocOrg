package dev.docorg.docorg

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import android.security.keystore.UserNotAuthenticatedException
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.security.KeyStore
import java.security.MessageDigest
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/** Debug-only synthetic test. Never used by the wallet or with real keys. */
class KeystoreProbeActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var button: Button
    private var alias: String? = null
    private var cancellation: CancellationSignal? = null
    private var generation = 0
    private var foreground = false
    private var denialDetail = "unknown"
    private var encrypted: ByteArray? = null
    private var iv: ByteArray? = null
    private val aad = "DocSafe synthetic keystore probe v1".toByteArray(Charsets.UTF_8)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply {
            textSize = 16f
            text = "Synthetic security test. No documents or vault keys are used.\n\nTap Start to request system authentication twice."
            setPadding(24, 24, 24, 24)
        }
        button = Button(this).apply {
            text = "Start synthetic test"
            setOnClickListener { begin() }
        }
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 32, 32, 32)
            addView(status)
            addView(button)
        }
        setContentView(layout)
    }

    private fun begin() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            status.text = "Not supported by this probe on Android below 11. No weaker fallback was used."
            return
        }
        runProbe()
    }

    @TargetApi(30)
    private fun runProbe() {
        val keyguard = getSystemService(KeyguardManager::class.java)
        val allowed = BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        if (keyguard == null || !keyguard.isDeviceSecure ||
            getSystemService(BiometricManager::class.java).canAuthenticate(allowed) != BiometricManager.BIOMETRIC_SUCCESS
        ) {
            status.text = "A supported screen lock or strong biometric is required for this test."
            return
        }
        if (!cleanup()) {
            status.text = "Could not remove the previous synthetic test key."
            return
        }
        val token = ++generation
        button.isEnabled = false
        try {
            val name = "docsafe.synthetic.probe.${UUID.randomUUID()}"
            alias = name
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            generator.init(
                KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setUserAuthenticationRequired(true)
                    .setUserAuthenticationParameters(
                        0, KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL,
                    )
                    .build(),
            )
            val key = generator.generateKey()
            val backing = backingDescription(key)
            val unauthenticated = deniesUnauthenticatedUse(key)
            if (!unauthenticated) {
                finishTest("INCONCLUSIVE: could not establish an authentication-required denial. Detail: $denialDetail")
                return
            }
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
            status.text = "Authentication required. Key backing: $backing."
            prompt(cipher, token, "Authenticate to wrap a synthetic key") { authorized ->
                try {
                    authorized.updateAAD(aad)
                    val sample = ByteArray(32) { it.toByte() }
                    encrypted = try { authorized.doFinal(sample) } finally { sample.fill(0) }
                    iv = authorized.iv.copyOf()
                    Handler(Looper.getMainLooper()).post {
                        if (token == generation && foreground && !isFinishing) startDecrypt(key, backing, token)
                    }
                } catch (e: Exception) {
                    finishTest("FAILED during wrapping: ${e.javaClass.simpleName}")
                }
            }
        } catch (e: Exception) {
            finishTest("Could not run test: ${e.javaClass.simpleName}")
        }
    }

    @TargetApi(30)
    private fun startDecrypt(key: SecretKey, backing: String, token: Int) {
        try {
            val ciphertext = encrypted ?: error("Missing synthetic ciphertext")
            val nonce = iv ?: error("Missing synthetic nonce")
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, nonce))
            prompt(cipher, token, "Authenticate to unwrap the synthetic key") { authorized ->
                try {
                    authorized.updateAAD(aad)
                    val actual = authorized.doFinal(ciphertext)
                    val expected = ByteArray(32) { it.toByte() }
                    val same = try { MessageDigest.isEqual(actual, expected) } finally {
                        actual.fill(0); expected.fill(0)
                    }
                    finishTest(if (same) "PASS: per-operation authentication and synthetic wrap/unwrap. Key backing: $backing." else "FAILED: synthetic key mismatch.")
                } catch (e: Exception) {
                    finishTest("FAILED during unwrapping: ${e.javaClass.simpleName}")
                }
            }
        } catch (e: Exception) {
            finishTest("Could not start unwrap: ${e.javaClass.simpleName}")
        }
    }

    @TargetApi(30)
    private fun prompt(cipher: Cipher, token: Int, title: String, success: (Cipher) -> Unit) {
        val signal = CancellationSignal()
        cancellation = signal
        val prompt = BiometricPrompt.Builder(this)
            .setTitle(title)
            .setSubtitle("DocSafe debug test · synthetic data only")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            .build()
        prompt.authenticate(BiometricPrompt.CryptoObject(cipher), signal, mainExecutor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    if (token != generation || isFinishing) return
                    cancellation = null
                    val authorized = result.cryptoObject?.cipher
                    if (authorized == null) finishTest("FAILED: no authenticated cipher returned.") else success(authorized)
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (token == generation && !isFinishing) finishTest("Authentication cancelled or unavailable (code $errorCode).")
                }
            })
    }

    private fun deniesUnauthenticatedUse(key: SecretKey): Boolean {
        return try {
            val attempt = Cipher.getInstance("AES/GCM/NoPadding")
            attempt.init(Cipher.ENCRYPT_MODE, key)
            attempt.doFinal(ByteArray(32)).fill(0)
            denialDetail = "operation unexpectedly succeeded"
            false
        } catch (e: Exception) {
            var cause: Throwable? = e
            val classes = mutableListOf<String>()
            while (cause != null) {
                classes.add(cause.javaClass.simpleName)
                if (cause is UserNotAuthenticatedException) {
                    denialDetail = "UserNotAuthenticatedException"
                    return true
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    cause is android.security.KeyStoreException && cause.requiresUserAuthentication()
                ) {
                    denialDetail = "KeyStoreException requires user authentication"
                    return true
                }
                cause = cause.cause
            }
            denialDetail = classes.joinToString(" → ")
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun backingDescription(key: SecretKey): String {
        return try {
            val factory = SecretKeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            val info = factory.getKeySpec(key, KeyInfo::class.java) as KeyInfo
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                when (info.securityLevel) {
                    KeyProperties.SECURITY_LEVEL_STRONGBOX -> "StrongBox"
                    KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT -> "trusted execution environment"
                    KeyProperties.SECURITY_LEVEL_SOFTWARE -> "software"
                    else -> "unknown"
                }
            } else if (info.isInsideSecureHardware) "hardware" else "software or unknown"
        } catch (_: Exception) { "unknown" }
    }

    private fun finishTest(message: String) {
        val cleaned = cleanup()
        status.text = if (cleaned) message else "$message Synthetic key cleanup failed."
        button.isEnabled = true
    }

    private fun cleanup(): Boolean {
        ++generation
        cancellation?.cancel()
        cancellation = null
        encrypted?.fill(0); encrypted = null
        iv?.fill(0); iv = null
        val name = alias ?: return true
        return try {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(name) }
            alias = null
            true
        } catch (_: Exception) {
            // Keep the alias in memory so a later cleanup can retry.
            false
        }
    }

    override fun onStart() {
        super.onStart()
        foreground = true
    }

    override fun onStop() {
        foreground = false
        super.onStop()
        if (alias != null) {
            cleanup()
            status.text = "Test stopped; no synthetic result was retained."
            button.isEnabled = true
        }
    }

    override fun onDestroy() {
        cleanup()
        super.onDestroy()
    }
}
