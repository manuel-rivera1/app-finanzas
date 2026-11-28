package com.financontrol.financontrol

import java.security.MessageDigest
import java.text.Normalizer
import java.util.Locale

internal enum class CaptureBank(val id: String, val androidPackage: String) {
    NEQUI("nequi", "com.nequi.MobileApp"),
    BANCOLOMBIA("bancolombia", "co.com.bancolombia.personas.superapp"),
    NU("nu", "com.nu.production");

    companion object {
        fun fromId(id: String) = entries.firstOrNull { it.id == id }

        fun fromPackage(packageName: String) = entries.firstOrNull { it.androidPackage == packageName }
    }
}

internal data class ParsedBankOperation(val type: String, val amount: Long)

internal data class BankCapture(
    val captureId: String,
    val bank: CaptureBank,
    val operation: ParsedBankOperation,
    val dateMs: Long,
) {
    fun toMap() = mapOf(
        "captureId" to captureId,
        "bank" to bank.id,
        "type" to operation.type,
        "amount" to operation.amount,
        "dateMs" to dateMs,
    )

    companion object {
        val acceptedDates = 946_684_800_000L until 4_133_980_800_000L

        fun fromNotification(
            key: String,
            bank: CaptureBank,
            operation: ParsedBankOperation,
            notificationTime: Long,
            postTime: Long,
        ): BankCapture {
            val dateMs = notificationTime.takeIf { it in acceptedDates && it <= postTime } ?: postTime
            val identity = sha256("capture\u0000${bank.id}\u0000$key\u0000$dateMs")
            return BankCapture(identity, bank, operation, dateMs)
        }
    }
}

internal fun sha256(value: String): String = MessageDigest.getInstance("SHA-256")
    .digest(value.toByteArray(Charsets.UTF_8))
    .joinToString("") { "%02x".format(Locale.ROOT, it) }

// These experimental expressions cover synthetic examples only. Review is always required.
internal object BankNotificationParsers {
    private val combiningMarks = Regex("\\p{M}+")
    private val space = Regex("[\\s\\p{Z}]+")
    private val sensitive = Regex(
        "\\b(?:otp|pin|cvv|cvc|codigos?|password|contrasenas?|claves?|" +
            "autentica\\w*|verifica\\w*|inicia(?:r|ste)? sesion|inicio de sesion|" +
            "inicio de cuenta|token|seguridad|confirma\\w*|autoriza\\w*|activacion|" +
            "recovery|passcode|login|sign[ -]?in|verification)\\b|https?://",
    )
    private val incomplete = Regex(
        "\\b(?:rechaza\\w*|declina\\w*|fallid[ao]s?|pendiente|anula\\w*|reversa\\w*|" +
            "reembols\\w*|reinteg\\w*|recordatorio|solicitud|promocion|programa\\w*)\\b",
    )

    fun parse(bank: CaptureBank, fields: List<String>): ParsedBankOperation? {
        if (fields.isEmpty() || fields.any { it.length > 1_024 }) return null
        val normalized = fields.map(::normalize).filter(String::isNotEmpty).distinct()
        if (normalized.any { sensitive.containsMatchIn(it) || incomplete.containsMatchIn(it) }) return null
        val parser = when (bank) {
            CaptureBank.NEQUI -> NequiParser
            CaptureBank.BANCOLOMBIA -> BancolombiaParser
            CaptureBank.NU -> NuParser
        }
        return normalized.mapNotNull(parser::parse).distinct().singleOrNull()
    }

    private fun normalize(value: String) = Normalizer.normalize(value, Normalizer.Form.NFD)
        .replace(combiningMarks, "")
        .lowercase(Locale.ROOT)
        .replace(space, " ")
        .trim()
}

private class OperationParser(private vararg val patterns: Pair<String, Regex>) {
    fun parse(text: String): ParsedBankOperation? {
        val matches = patterns.mapNotNull { (type, pattern) ->
            val value = pattern.matchEntire(text)?.groupValues?.get(1)
                ?: return@mapNotNull null
            val amount = value.replace(".", "").toLongOrNull()
                ?.takeIf { it in 1..1_000_000_000_000L }
                ?: return@mapNotNull null
            ParsedBankOperation(type, amount)
        }
        return matches.singleOrNull()
    }
}

private const val wholePesos =
    "(?:\\$\\s*|cop\\s+)([0-9]{1,3}(?:\\.[0-9]{3}){1,5}|[0-9]{1,16})(?:,00)?(?:\\s+cop)?"
private const val terminal = "[.!]?"
private const val party = "[^.!?$]{1,90}"

private val NequiParser = OperationParser(
    "income" to Regex("(?:nequi: )?(?:recibiste|te enviaron) $wholePesos(?: de $party)?$terminal"),
    "expense" to Regex("(?:nequi: )?(?:enviaste|pagaste) $wholePesos(?: a $party)?$terminal"),
)

private val BancolombiaParser = OperationParser(
    "income" to Regex("bancolombia: (?:recibiste|te consignaron) $wholePesos(?: de $party)?$terminal"),
    "expense" to Regex("bancolombia: (?:compraste por|pagaste|transferiste) $wholePesos(?: (?:en|a) $party)?$terminal"),
)

private val NuParser = OperationParser(
    "income" to Regex("(?:nu: )?transferencia recibida por $wholePesos(?: de $party)?$terminal"),
    "expense" to Regex("(?:nu: )?(?:compra aprobada por|transferencia enviada por) $wholePesos(?: (?:en|a) $party)?$terminal"),
)
