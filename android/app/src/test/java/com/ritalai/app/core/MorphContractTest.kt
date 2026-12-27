package com.ritalai.app.core

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.popup.PopupEntry
import com.ritalai.app.core.popup.PopupPlacement
import com.ritalai.app.core.service.SmartContextDetector
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MorphContractTest {

    @Test
    fun shouldTriggerAutoPopup_respectsSmartConverterFlag() {
        assertTrue(PopupEntry.shouldTriggerAutoPopup("Hello world", smartConverterEnabled = false))
        assertFalse(PopupEntry.shouldTriggerAutoPopup("250 USD", smartConverterEnabled = false))
        assertTrue(PopupEntry.shouldTriggerAutoPopup("250 USD", smartConverterEnabled = true))
        assertFalse(PopupEntry.shouldTriggerAutoPopup("a", smartConverterEnabled = true))
        assertFalse(PopupEntry.shouldTriggerAutoPopup("123", smartConverterEnabled = true))
    }

    @Test
    fun smartContextDetector_formatsThousandSeparators() {
        val detection = SmartContextDetector.detect("250 USD", AppLanguage.ENGLISH)
        assertNotNull(detection)
        assertTrue(
            "Expected thousand-separated EGP amount in: ${detection?.formattedResult}",
            detection!!.formattedResult.contains("12,375 EGP"),
        )
    }

    @Test
    fun morphAnchorYFraction_clampsWithinSafeRange() {
        assertEquals(0.12f, PopupPlacement.morphAnchorYFraction(0f, 500f, 400f), 0.0001f)
        assertEquals(0.88f, PopupPlacement.morphAnchorYFraction(2000f, 500f, 400f), 0.0001f)
        assertEquals(0.50f, PopupPlacement.morphAnchorYFraction(700f, 500f, 400f), 0.0001f)
        assertEquals(0.12f, PopupPlacement.morphAnchorYFraction(100f, 500f, 0f), 0.0001f)
    }
}
