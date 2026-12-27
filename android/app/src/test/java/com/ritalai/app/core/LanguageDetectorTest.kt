package com.ritalai.app.core

import com.ritalai.app.core.model.LanguageDetector
import org.junit.Assert.assertEquals
import org.junit.Test

class LanguageDetectorTest {
    private fun check(expected: String, text: String) =
        assertEquals(text, expected, LanguageDetector.detectSourceISO(text))

    @Test
    fun shortEnglishIsNotTakenForAnotherLatinLanguage() {
        check("en", "I am a student")
        check("en", "I have a car")
    }

    @Test
    fun oneForeignCharacterDoesNotDecide() {
        check("en", "The angle α is small")
        check("en", "The value of π is about three")
        check("en", "The Arabic word for book is كتاب")
    }

    @Test
    fun dominantScriptWins() {
        check("ar", "أنا أستخدم تطبيق Android كل يوم")
        check("ja", "私は学生です")
        check("el", "π")
    }
}
