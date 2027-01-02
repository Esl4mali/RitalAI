package com.ritalai.app.core.service

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.CurrencyConversionItem
import com.ritalai.app.core.model.SmartContextDetection
import com.ritalai.app.core.model.SmartContextKind
import com.ritalai.app.core.rustcore.SmartContextKind as CoreKind
import com.ritalai.app.core.rustcore.detectSmartContext

/** The converter lives in the shared core (`crates/ritalai-core`); this maps its result to app types. */
object SmartContextDetector {
    fun detect(text: String, uiLanguage: AppLanguage): SmartContextDetection? {
        val found = detectSmartContext(text, if (uiLanguage == AppLanguage.ARABIC) "ar" else "en") ?: return null
        val kind = when (val k = found.kind) {
            is CoreKind.HexColor ->
                SmartContextKind.HexColor(k.hex, k.r.toFloat(), k.g.toFloat(), k.b.toFloat(), k.hslText)
            is CoreKind.Currency -> SmartContextKind.Currency(
                k.sourceFormatted,
                k.conversions.map { CurrencyConversionItem(it.code, it.formatted) },
            )
            is CoreKind.UnitConversion -> SmartContextKind.UnitConversion(k.sourceFormatted, k.targetFormatted)
            is CoreKind.MathResult -> SmartContextKind.MathResult(k.expression, k.result)
            is CoreKind.FormattedJson -> SmartContextKind.FormattedJSON(k.pretty)
        }
        return SmartContextDetection(found.title, found.subtitle, found.formattedResult, kind)
    }
}
