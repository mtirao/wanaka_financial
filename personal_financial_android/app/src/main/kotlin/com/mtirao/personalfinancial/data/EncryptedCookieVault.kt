package com.mtirao.personalfinancial.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Persistent OkHttp [CookieJar] encrypting `wanaka_session` cookies at rest using
 * an Android Keystore AES-256-GCM key (mirrors iOS Keychain `SessionCookieVault`).
 *
 * The app never reads or stores tokens directly; OkHttp manages cookies transparently.
 */
class EncryptedCookieVault(context: Context) : CookieJar {
    @Serializable
    private data class StoredCookie(
        val name: String,
        val value: String,
        val domain: String,
        val path: String,
        val expiresAt: Long,
        val secure: Boolean,
        val httpOnly: Boolean,
        val hostOnly: Boolean,
        val persistent: Boolean,
    )

    private val lock = Any()
    private val file = File(context.filesDir, "session_cookies.enc")
    private val json = Json { ignoreUnknownKeys = true }
    private val cookiesByHost = mutableMapOf<String, MutableList<StoredCookie>>()

    init {
        loadLocked()
    }

    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
        if (cookies.isEmpty()) return
        synchronized(lock) {
            val host = url.host
            val list = cookiesByHost.getOrPut(host) { mutableListOf() }
            val now = System.currentTimeMillis()
            for (cookie in cookies) {
                list.removeAll { it.name == cookie.name && it.domain == cookie.domain && it.path == cookie.path }
                val isClearing = cookie.expiresAt <= now || cookie.value.isEmpty()
                if (!isClearing) {
                    // Keep session cookies across process kills for up to 30 days (backend enforces real expiry).
                    val effectiveExpiry = if (cookie.persistent) cookie.expiresAt else now + SESSION_FALLBACK_MS
                    list.add(
                        StoredCookie(
                            name = cookie.name,
                            value = cookie.value,
                            domain = cookie.domain,
                            path = cookie.path,
                            expiresAt = effectiveExpiry,
                            secure = cookie.secure,
                            httpOnly = cookie.httpOnly,
                            hostOnly = cookie.hostOnly,
                            persistent = cookie.persistent,
                        )
                    )
                }
            }
            if (list.isEmpty()) cookiesByHost.remove(host)
            persistLocked()
        }
    }

    override fun loadForRequest(url: HttpUrl): List<Cookie> {
        synchronized(lock) {
            val now = System.currentTimeMillis()
            val stored = cookiesByHost[url.host] ?: return emptyList()
            val valid = stored.filter { it.expiresAt > now }
            if (valid.size != stored.size) {
                if (valid.isEmpty()) cookiesByHost.remove(url.host) else cookiesByHost[url.host] = valid.toMutableList()
                persistLocked()
            }
            return valid.mapNotNull { c ->
                val builder = Cookie.Builder()
                    .name(c.name)
                    .value(c.value)
                    .path(c.path)
                    .expiresAt(c.expiresAt)
                if (c.hostOnly) builder.hostOnlyDomain(c.domain) else builder.domain(c.domain)
                if (c.secure) builder.secure()
                if (c.httpOnly) builder.httpOnly()
                val built = builder.build()
                if (built.matches(url)) built else null
            }
        }
    }

    fun clearForHost(host: String) {
        synchronized(lock) {
            if (cookiesByHost.remove(host) != null) {
                persistLocked()
            }
        }
    }

    fun clearAll() {
        synchronized(lock) {
            cookiesByHost.clear()
            runCatching { file.delete() }
        }
    }

    private fun getOrCreateKey(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun persistLocked() {
        runCatching {
            if (cookiesByHost.isEmpty()) {
                file.delete()
                return
            }
            val plaintext = json.encodeToString(cookiesByHost).toByteArray(Charsets.UTF_8)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
            val iv = cipher.iv
            val ciphertext = cipher.doFinal(plaintext)
            val payload = ByteArray(1 + iv.size + ciphertext.size)
            payload[0] = iv.size.toByte()
            System.arraycopy(iv, 0, payload, 1, iv.size)
            System.arraycopy(ciphertext, 0, payload, 1 + iv.size, ciphertext.size)
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeBytes(payload)
            if (!tmp.renameTo(file)) {
                file.writeBytes(payload)
                tmp.delete()
            }
        }
    }

    private fun loadLocked() {
        runCatching {
            if (!file.exists()) return
            val payload = file.readBytes()
            if (payload.size < 2) return
            val ivLen = payload[0].toInt() and 0xFF
            if (payload.size <= 1 + ivLen) return
            val iv = payload.copyOfRange(1, 1 + ivLen)
            val ciphertext = payload.copyOfRange(1 + ivLen, payload.size)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
            val plaintext = cipher.doFinal(ciphertext).toString(Charsets.UTF_8)
            val loaded = json.decodeFromString<Map<String, List<StoredCookie>>>(plaintext)
            cookiesByHost.clear()
            loaded.forEach { (k, v) -> cookiesByHost[k] = v.toMutableList() }
        }.onFailure {
            cookiesByHost.clear()
        }
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "com.mtirao.personalfinancial.session_cookie_key"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val SESSION_FALLBACK_MS = 30L * 24 * 60 * 60 * 1000
    }
}
