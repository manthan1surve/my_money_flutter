package com.example.my_money_flutter

import android.content.Context
import java.util.Locale
import java.util.regex.Pattern

data class ParsedBankMessage(
    val kind: String, // "debit", "sent", "received"
    val amount: Double,
    val accountHint: String,
    val note: String,
    val rawText: String,
    val timestampMs: Long
) {
    val defaultTransactionType: String
        get() = when (kind) {
            "received" -> "income"
            else -> "expense"
        }
}

object BankMessageParser {
    private val otpOrSpamRegex = Regex(
        """\b(otp|one\s*time\s*password|verification\s*code|login\s*code|cvv|pin\s*is)\b""",
        RegexOption.IGNORE_CASE
    )

    // Strip balance clauses so we never pick "Clr bal Rs.3685.60" as the transaction amount.
    private val balanceClauseRegex = Regex(
        """(clr\s*bal|avl\s*bal|available\s*bal(?:ance)?|bal(?:ance)?\s*(?:is|:))\b.*$""",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
    )

    private val notYouRegex = Regex(
        """not\s*you\s*\?.*$""",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
    )

    private val currencyAmountRegex = Pattern.compile(
        """(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]{1,2})?)""",
        Pattern.CASE_INSENSITIVE
    )

    private val accountRegex = Pattern.compile(
        """(?:a/c|ac|acct|account)\s*(?:no\.?\s*)?([xX*]*\d{3,4})""",
        Pattern.CASE_INSENSITIVE
    )

    private val upiPathRegex = Pattern.compile(
        """UPI/(?:DEBIT|CREDIT)/[^/]+/([^/\s]+)/([^\n.]+)""",
        Pattern.CASE_INSENSITIVE
    )

    private val atmRegex = Pattern.compile(
        """ATM\+([A-Za-z0-9,.\-/\s]+?)(?:\.|$)""",
        Pattern.CASE_INSENSITIVE
    )

    // Order matters: check "sent" BEFORE "debit" because messages like
    // "Sent Rs.1350.00 from NKGSB Bank A/C X544 ... UPI/DEBIT/..." contain both.
    private val sentRegex = Regex(
        """\b(sent|paid|transferred|transfer)\b""",
        RegexOption.IGNORE_CASE
    )
    private val receivedRegex = Regex(
        """\b(received|credited|credit|deposited|refund(?:ed)?)\b|upi/credit""",
        RegexOption.IGNORE_CASE
    )
    private val debitRegex = Regex(
        """\b(debited|debit|withdrawn|spent|purchased|deducted)\b""",
        RegexOption.IGNORE_CASE
    )

    private const val DEDUP_WINDOW_MS = 120_000L
    private const val BURST_DEDUP_WINDOW_MS = 15_000L
    private const val DEDUP_PREFS_NAME = "ducat_bank_dedup_prefs"
    private const val KEY_RECENT_ENTRIES = "recent_entries"
    private val recentMessages = object : LinkedHashMap<String, Long>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Long>?): Boolean {
            return size > 50
        }
    }

    fun parse(rawText: String, timestampMs: Long = System.currentTimeMillis()): ParsedBankMessage? {
        val text = rawText.trim()
        if (text.isEmpty()) return null
        if (otpOrSpamRegex.containsMatchIn(text)) return null

        val cleanedForAmount = text
            .replace(notYouRegex, "")
            .replace(balanceClauseRegex, "")

        val kind = when {
            sentRegex.containsMatchIn(cleanedForAmount) -> "sent"
            receivedRegex.containsMatchIn(cleanedForAmount) -> "received"
            debitRegex.containsMatchIn(cleanedForAmount) -> "debit"
            else -> return null
        }

        val amount = extractAmount(cleanedForAmount) ?: return null
        if (amount <= 0.0) return null

        val accountHint = extractAccountHint(text)
        val note = extractNote(cleanedForAmount, kind)

        return ParsedBankMessage(
            kind = kind,
            amount = amount,
            accountHint = accountHint,
            note = note,
            rawText = text,
            timestampMs = timestampMs
        )
    }

    @Synchronized
    fun isDuplicateAndMark(context: Context, parsed: ParsedBankMessage): Boolean {
        val now = System.currentTimeMillis()
        // Normalize "sent" and "debit" to "out" so an SMS ("debited") and a UPI/app alert ("sent")
        // for the same transaction deduplicate properly even if accountHint is omitted in one of them.
        val direction = if (parsed.kind == "received") "in" else "out"
        val formattedAmt = String.format(Locale.US, "%.2f", parsed.amount)
        val baseKey = "$direction|$formattedAmt"
        val burstKey = "amt|$formattedAmt"

        val prefs = context.applicationContext.getSharedPreferences(DEDUP_PREFS_NAME, Context.MODE_PRIVATE)
        if (recentMessages.isEmpty()) {
            val saved = prefs.getString(KEY_RECENT_ENTRIES, null)
            if (!saved.isNullOrEmpty()) {
                for (entry in saved.split(";")) {
                    val parts = entry.split("=")
                    if (parts.size == 2) {
                        val ts = parts[1].toLongOrNull()
                        if (ts != null && (now - ts) < DEDUP_WINDOW_MS) {
                            recentMessages[parts[0]] = ts
                        }
                    }
                }
            }
        }

        // Prune expired entries
        val iter = recentMessages.entries.iterator()
        while (iter.hasNext()) {
            if ((now - iter.next().value) >= DEDUP_WINDOW_MS) {
                iter.remove()
            }
        }

        val prevBurst = recentMessages[burstKey]
        if (prevBurst != null && (now - prevBurst) < BURST_DEDUP_WINDOW_MS) {
            return true
        }

        val previous = recentMessages[baseKey]
        if (previous != null && (now - previous) < DEDUP_WINDOW_MS) {
            return true
        }

        recentMessages[burstKey] = now
        recentMessages[baseKey] = now
        val serialized = recentMessages.entries.joinToString(";") { "${it.key}=${it.value}" }
        prefs.edit().putString(KEY_RECENT_ENTRIES, serialized).apply()
        return false
    }

    private fun extractAmount(text: String): Double? {
        val matcher = currencyAmountRegex.matcher(text)
        if (matcher.find()) {
            val raw = matcher.group(1)?.replace(",", "") ?: return null
            return raw.toDoubleOrNull()
        }
        return null
    }

    private fun extractAccountHint(text: String): String {
        val matcher = accountRegex.matcher(text)
        if (matcher.find()) {
            return matcher.group(1)?.trim()?.uppercase(Locale.US) ?: ""
        }
        return ""
    }

    private fun extractNote(cleanedText: String, kind: String): String {
        val upiMatcher = upiPathRegex.matcher(cleanedText)
        if (upiMatcher.find()) {
            val vpa = upiMatcher.group(1)?.trim() ?: ""
            val name = upiMatcher.group(2)?.trim() ?: ""
            if (name.length >= 2) {
                return name
            }
            if (name.isNotEmpty() && vpa.isNotEmpty()) {
                return "$name ($vpa)"
            }
            if (vpa.isNotEmpty()) {
                return vpa
            }
        }

        val atmMatcher = atmRegex.matcher(cleanedText)
        if (atmMatcher.find()) {
            val location = atmMatcher.group(1)?.trim() ?: ""
            if (location.isNotEmpty()) {
                return "ATM $location"
            }
        }

        // Fallback generic merchant/counterparty extraction
        val genericPattern = Pattern.compile(
            """\b(?:to|from|at|by|via)\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,35}?)(?:\s+(?:on|via|ref|upi|avl|clr|$))""",
            Pattern.CASE_INSENSITIVE
        )
        val genericMatcher = genericPattern.matcher(cleanedText)
        if (genericMatcher.find()) {
            val candidate = genericMatcher.group(1)?.trim() ?: ""
            if (candidate.isNotEmpty() && !candidate.equals("NKGSB Bank", ignoreCase = true)) {
                return candidate
            }
        }

        return when (kind) {
            "sent" -> "UPI / Bank Transfer"
            "received" -> "Bank Credit"
            else -> "Bank Debit"
        }
    }
}

