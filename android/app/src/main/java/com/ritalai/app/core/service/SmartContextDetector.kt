package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.CurrencyConversionItem
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartContextKind
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

object SmartContextDetector {
    val defaultUSDRates: Map<String, Double> = mapOf(
        "USD" to 1.0,
        "EUR" to 0.92,
        "GBP" to 0.79,
        "SAR" to 3.75,
        "AED" to 3.67,
        "EGP" to 49.50,
        "KWD" to 0.31,
        "TRY" to 35.0,
    )

    private val hexRegex = Regex("^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$")
    private val tempRegex = Regex("^(-?\\d+(?:\\.\\d+)?)\\s*°?\\s*([CFcf])$")
    private val unitRegex = Regex("^(\\d+(?:\\.\\d+)?)\\s*(miles|mile|mi|km|ft|feet|inch|inches|in|cm|lbs|lb|kg|oz|g)$", RegexOption.IGNORE_CASE)
    private val currSymRegex = Regex("^([$€£])\\s*(\\d+(?:,\\d{3})*(?:\\.\\d+)?)$")
    private val currCodeRegex = Regex("^(\\d+(?:,\\d{3})*(?:\\.\\d+)?)\\s*(USD|EUR|GBP|SAR|AED|EGP|KWD|TRY)$", RegexOption.IGNORE_CASE)
    private val negNumRegex = Regex("^-\\d+(?:\\.\\d+)?$")
    private val dateRegex = Regex("^\\d{2,4}-\\d{1,2}-\\d{2,4}$")
    private val slashDateRegex = Regex("^\\d{1,4}/\\d{1,2}/\\d{1,4}$")
    private val bareRatioRegex = Regex("^\\d{1,4}/\\d{1,4}$")
    private val phoneHyphenRegex = Regex("^\\+?\\d{2,4}(?:-\\d{2,5}){2,}$")

    fun detect(
        text: String,
        uiLanguage: AppLanguage,
        rates: Map<String, Double> = defaultUSDRates,
    ): SmartContextDetection? {
        val trimmed = text.trim()
        if (trimmed.isEmpty() || trimmed.length > 2500) return null
        return detectHexColor(trimmed, uiLanguage)
            ?: detectJSON(trimmed, uiLanguage)
            ?: detectTemperature(trimmed, uiLanguage)
            ?: detectUnit(trimmed, uiLanguage)
            ?: detectCurrency(trimmed, uiLanguage, rates)
            ?: detectMath(trimmed, uiLanguage)
    }

    private fun detectHexColor(text: String, lang: AppLanguage): SmartContextDetection? {
        val match = hexRegex.matchEntire(text) ?: return null
        val rawHex = match.groupValues[1].uppercase()
        val fullHex = if (rawHex.length == 3) rawHex.map { "$it$it" }.joinToString("") else rawHex
        val value = fullHex.toLongOrNull(16) ?: return null
        val rInt = ((value shr 16) and 0xFF).toInt()
        val gInt = ((value shr 8) and 0xFF).toInt()
        val bInt = (value and 0xFF).toInt()
        val r = rInt / 255f
        val g = gInt / 255f
        val b = bInt / 255f
        val hsl = rgbToHsl(r, g, b)
        val displayHex = "#$fullHex"
        val rgbText = "rgb($rInt, $gInt, $bInt)"
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "معاينة اللون" else "Color Preview",
            subtitle = rgbText,
            formattedResult = "$displayHex\n$rgbText\n$hsl",
            kind = SmartContextKind.HexColor(displayHex, r, g, b, hsl),
        )
    }

    private fun rgbToHsl(r: Float, g: Float, b: Float): String {
        val maxC = maxOf(r, g, b)
        val minC = minOf(r, g, b)
        val delta = maxC - minC
        val l = (maxC + minC) / 2f
        var h = 0f
        var s = 0f
        if (delta > 0.0001f) {
            s = delta / (1f - abs(2f * l - 1f))
            h = when (maxC) {
                r -> ((g - b) / delta) % 6f
                g -> ((b - r) / delta) + 2f
                else -> ((r - g) / delta) + 4f
            } * 60f
            if (h < 0f) h += 360f
        }
        return "hsl(${h.roundToInt()}, ${(s * 100f).roundToInt()}%, ${(l * 100f).roundToInt()}%)"
    }

    private fun detectJSON(text: String, lang: AppLanguage): SmartContextDetection? {
        val pretty = try {
            when {
                text.startsWith("{") && text.endsWith("}") -> JSONObject(text).toString(2)
                text.startsWith("[") && text.endsWith("]") -> JSONArray(text).toString(2)
                else -> return null
            }
        } catch (_: Exception) {
            return null
        }
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "تنسيق JSON" else "Format JSON",
            subtitle = if (lang == AppLanguage.ARABIC) "بيانات صالحة ومرتّبة" else "Valid prettified JSON",
            formattedResult = pretty,
            kind = SmartContextKind.FormattedJSON(pretty),
        )
    }

    private fun detectTemperature(text: String, lang: AppLanguage): SmartContextDetection? {
        val match = tempRegex.matchEntire(text) ?: return null
        val value = match.groupValues[1].toDoubleOrNull() ?: return null
        val unit = match.groupValues[2].uppercase()
        val (src, dst) = if (unit == "F") {
            "${formatNumber(value)}°F" to "${formatNumber((value - 32.0) * 5.0 / 9.0)}°C"
        } else {
            "${formatNumber(value)}°C" to "${formatNumber(value * 9.0 / 5.0 + 32.0)}°F"
        }
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "تحويل الحرارة" else "Temperature",
            subtitle = "$src = $dst",
            formattedResult = "$src = $dst",
            kind = SmartContextKind.UnitConversion(src, dst),
        )
    }

    private fun detectUnit(text: String, lang: AppLanguage): SmartContextDetection? {
        val match = unitRegex.matchEntire(text) ?: return null
        val value = match.groupValues[1].toDoubleOrNull() ?: return null
        val unit = match.groupValues[2].lowercase()
        val (src, dst) = when (unit) {
            "mi", "mile", "miles" -> "${formatNumber(value)} mi" to "${formatNumber(value * 1.60934)} km"
            "km" -> "${formatNumber(value)} km" to "${formatNumber(value / 1.60934)} mi"
            "ft", "feet" -> "${formatNumber(value)} ft" to "${formatNumber(value * 0.3048)} m"
            "in", "inch", "inches" -> "${formatNumber(value)} in" to "${formatNumber(value * 2.54)} cm"
            "cm" -> "${formatNumber(value)} cm" to "${formatNumber(value / 2.54)} in"
            "lb", "lbs" -> "${formatNumber(value)} lb" to "${formatNumber(value * 0.453592)} kg"
            "kg" -> "${formatNumber(value)} kg" to "${formatNumber(value / 0.453592)} lb"
            "oz" -> "${formatNumber(value)} oz" to "${formatNumber(value * 28.3495)} g"
            "g" -> "${formatNumber(value)} g" to "${formatNumber(value / 28.3495)} oz"
            else -> return null
        }
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "تحويل الوحدات" else "Unit Conversion",
            subtitle = "$src = $dst",
            formattedResult = "$src = $dst",
            kind = SmartContextKind.UnitConversion(src, dst),
        )
    }

    private fun detectCurrency(text: String, lang: AppLanguage, rates: Map<String, Double>): SmartContextDetection? {
        var code: String? = null
        var amount: Double? = null

        currSymRegex.matchEntire(text)?.let { m ->
            amount = m.groupValues[2].replace(",", "").toDoubleOrNull()
            code = when (m.groupValues[1]) {
                "$" -> "USD"
                "€" -> "EUR"
                else -> "GBP"
            }
        }
        if (code == null) {
            currCodeRegex.matchEntire(text)?.let { m ->
                amount = m.groupValues[1].replace(",", "").toDoubleOrNull()
                code = m.groupValues[2].uppercase()
            }
        }

        val srcCode = code ?: return null
        val value = amount ?: return null
        val srcRate = rates[srcCode] ?: return null
        if (srcRate <= 0.0) return null

        val usdAmount = value / srcRate
        val items = listOf("USD", "SAR", "AED", "EGP", "EUR")
            .filter { it != srcCode }
            .mapNotNull { target ->
                val r = rates[target] ?: return@mapNotNull null
                CurrencyConversionItem(target, "${formatNumber(usdAmount * r)} $target")
            }
        if (items.isEmpty()) return null
        val srcFormatted = "${formatNumber(value)} $srcCode"
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "تحويل العملة" else "Currency",
            subtitle = srcFormatted,
            formattedResult = "$srcFormatted\n${items.joinToString("\n") { it.formatted }}",
            kind = SmartContextKind.Currency(srcFormatted, items),
        )
    }

    private fun detectMath(text: String, lang: AppLanguage): SmartContextDetection? {
        val normalized = text
            .replace("×", "*")
            .replace("÷", "/")
            .replace(",", "")
            .trim()
        if (normalized.isEmpty()) return null
        val allowed = "0123456789+-*/(). "
        if (!normalized.all { it in allowed }) return null
        if (normalized.none { it.isDigit() } || normalized.none { it in "+-*/" }) return null
        val trimmed = text.trim()
        if (negNumRegex.matches(normalized) ||
            dateRegex.matches(trimmed) ||
            slashDateRegex.matches(trimmed) ||
            bareRatioRegex.matches(trimmed) ||
            phoneHyphenRegex.matches(normalized.replace(" ", ""))
        ) return null

        val result = MathParser(normalized).parse() ?: return null
        if (!result.isFinite()) return null
        val resultText = formatNumber(result)
        return SmartContextDetection(
            title = if (lang == AppLanguage.ARABIC) "حساب رياضي" else "Calculator",
            subtitle = "$text = $resultText",
            formattedResult = resultText,
            kind = SmartContextKind.MathResult(text, resultText),
        )
    }

    private class MathParser(private val input: String) {
        private var pos = 0
        private var depth = 0
        private val maxDepth = 40

        fun parse(): Double? {
            skipSpaces()
            val v = parseExpr() ?: return null
            skipSpaces()
            return if (pos == input.length) v else null
        }

        private fun skipSpaces() {
            while (pos < input.length && input[pos].isWhitespace()) pos++
        }

        private fun parseExpr(): Double? {
            if (++depth > maxDepth) { depth--; return null }
            try {
                var lhs = parseTerm() ?: return null
                while (true) {
                    skipSpaces()
                    if (pos >= input.length) break
                    val ch = input[pos]
                    if (ch == '+' || ch == '-') {
                        pos++
                        val rhs = parseTerm() ?: return null
                        lhs = if (ch == '+') lhs + rhs else lhs - rhs
                    } else break
                }
                return lhs
            } finally {
                depth--
            }
        }

        private fun parseTerm(): Double? {
            var lhs = parseFactor() ?: return null
            while (true) {
                skipSpaces()
                if (pos >= input.length) break
                val ch = input[pos]
                if (ch == '*' || ch == '/') {
                    pos++
                    val rhs = parseFactor() ?: return null
                    if (ch == '/') {
                        if (abs(rhs) < 1e-12) return null
                        lhs /= rhs
                    } else {
                        lhs *= rhs
                    }
                } else break
            }
            return lhs
        }

        private fun parseFactor(): Double? {
            if (++depth > maxDepth) { depth--; return null }
            try {
                skipSpaces()
                if (pos >= input.length) return null
                return when (input[pos]) {
                    '+' -> { pos++; parseFactor() }
                    '-' -> { pos++; parseFactor()?.unaryMinus() }
                    '(' -> {
                        pos++
                        val inner = parseExpr() ?: return null
                        skipSpaces()
                        if (pos >= input.length || input[pos] != ')') return null
                        pos++
                        inner
                    }
                    else -> parseNumber()
                }
            } finally {
                depth--
            }
        }

        private fun parseNumber(): Double? {
            skipSpaces()
            val start = pos
            var hasDot = false
            while (pos < input.length) {
                val c = input[pos]
                if (c.isDigit()) pos++
                else if (c == '.' && !hasDot) { hasDot = true; pos++ }
                else break
            }
            return if (pos > start) input.substring(start, pos).toDoubleOrNull() else null
        }
    }

    private fun formatNumber(value: Double): String {
        if (abs(kotlin.math.round(value) - value) < 0.005) {
            return String.format(Locale.US, "%.0f", kotlin.math.round(value))
        }
        return String.format(Locale.US, "%,.2f", value).trimEnd('0').trimEnd('.')
    }
}
