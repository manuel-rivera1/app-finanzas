package com.financontrol.financontrol

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal object BankCaptureStore {
    private const val preferencesName = "bank_capture"
    private const val envelopeKey = "encrypted_queue"
    private const val keyAlias = "financontrol.bank_capture.aes.v1"
    private const val ivSize = 12
    private const val capacity = 200
    private val authenticationData = "financontrol:bank_capture:v1".toByteArray(Charsets.UTF_8)

    private data class Session(
        val owner: String,
        val enabledBanks: Set<CaptureBank>,
        val captures: List<BankCapture>,
    )

    private var session: Session? = null
    private var loaded = false

    @Synchronized
    fun configure(context: Context, ownerId: String?, enabledBanks: Set<CaptureBank>?) {
        if (ownerId == null) {
            // Logout must also work if the encrypted queue can no longer be opened.
            save(context, null)
            return
        }
        val owner = ownerKey(ownerId)
        val current = load(context)
        val previous = current?.takeIf { it.owner == owner }
        if (previous == null && enabledBanks == null) {
            if (current != null) save(context, null)
            return
        }
        val banks = enabledBanks ?: previous?.enabledBanks.orEmpty()
        val captures = previous?.captures.orEmpty().filter { it.bank in banks }
        val next = Session(owner, banks, captures)
        if (next != previous) save(context, next)
    }

    @Synchronized
    fun status(context: Context): Map<String, Any> {
        val current = load(context)
        val count = current?.captures?.size ?: 0
        return mapOf(
            "enabledBanks" to current?.enabledBanks.orEmpty().map { it.id }.sorted(),
            "queuedCount" to count,
            "queueFull" to (count >= capacity),
        )
    }

    @Synchronized
    fun ownerFor(context: Context, bank: CaptureBank): String? =
        load(context)?.takeIf { bank in it.enabledBanks }?.owner

    @Synchronized
    fun store(context: Context, owner: String, capture: BankCapture): Boolean {
        val current = load(context) ?: return false
        if (current.owner != owner || capture.bank !in current.enabledBanks ||
            current.captures.size >= capacity || current.captures.any { it.captureId == capture.captureId }
        ) return false
        save(context, current.copy(captures = current.captures + capture))
        return true
    }

    @Synchronized
    fun drain(context: Context, ownerId: String): List<Map<String, Any>> =
        load(context)?.takeIf { it.owner == ownerKey(ownerId) }
            ?.captures.orEmpty().map(BankCapture::toMap)

    @Synchronized
    fun acknowledge(context: Context, ownerId: String, ids: Set<String>) {
        val current = load(context)?.takeIf { it.owner == ownerKey(ownerId) } ?: return
        val captures = current.captures.filterNot { it.captureId in ids }
        if (captures.size != current.captures.size) save(context, current.copy(captures = captures))
    }

    @Synchronized
    fun discardUnimported(context: Context) {
        val current = load(context) ?: return
        if (current.captures.isNotEmpty()) save(context, current.copy(captures = emptyList()))
    }

    private fun ownerKey(ownerId: String) = sha256("owner\u0000$ownerId")

    private fun load(context: Context): Session? {
        if (loaded) return session
        val encrypted = preferences(context).getString(envelopeKey, null)
        session = encrypted?.let(::decrypt)
        loaded = true
        return session
    }

    private fun save(context: Context, next: Session?) {
        val edit = preferences(context).edit()
        if (next == null) edit.remove(envelopeKey) else edit.putString(envelopeKey, encrypt(next))
        // The channel acknowledges an operation only after its queue update is durable.
        if (!edit.commit()) throw IOException("Could not write bank capture queue")
        session = next
        loaded = true
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)

    private fun encrypt(session: Session): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        cipher.updateAAD(authenticationData)
        val json = JSONObject()
            .put("owner", session.owner)
            .put("banks", JSONArray(session.enabledBanks.map { it.id }))
            .put("captures", JSONArray(session.captures.map { JSONObject(it.toMap()) }))
        val data = cipher.doFinal(json.toString().toByteArray(Charsets.UTF_8))
        check(cipher.iv.size == ivSize)
        return Base64.encodeToString(cipher.iv + data, Base64.NO_WRAP)
    }

    private fun decrypt(value: String): Session {
        val data = Base64.decode(value, Base64.NO_WRAP)
        require(data.size > ivSize)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, data, 0, ivSize))
        cipher.updateAAD(authenticationData)
        val json = JSONObject(cipher.doFinal(data, ivSize, data.size - ivSize).toString(Charsets.UTF_8))
        val banks = json.getJSONArray("banks")
        val captures = json.getJSONArray("captures")
        return Session(
            json.getString("owner"),
            (0 until banks.length()).mapNotNull { CaptureBank.fromId(banks.getString(it)) }.toSet(),
            (0 until captures.length()).mapNotNull { index ->
                val item = captures.getJSONObject(index)
                val bank = CaptureBank.fromId(item.getString("bank")) ?: return@mapNotNull null
                BankCapture(
                    item.getString("captureId"),
                    bank,
                    ParsedBankOperation(item.getString("type"), item.getLong("amount")),
                    item.getLong("dateMs"),
                )
            },
        )
    }

    private fun secretKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val current = store.getKey(keyAlias, null) as? SecretKey
        return current ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(
                keyAlias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build())
            generateKey()
        }
    }
}
