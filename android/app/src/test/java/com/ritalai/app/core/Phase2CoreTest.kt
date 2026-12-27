package com.ritalai.app.core

import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.ExternalExtension
import com.ritalai.app.core.model.SmartLanguageOrder
import com.ritalai.app.core.model.SmartParagraphExtractor
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.service.DictionaryAndReferenceService
import com.ritalai.app.core.service.GlossaryParser
import com.ritalai.app.data.GlossaryAndExtensionStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class Phase2CoreTest {
    @Test
    fun smartLanguageOrder_arabicInputPrioritizesEnglishThenRecent() {
        val ordered = SmartLanguageOrder.orderedForStrip(
            inputText = "مرحباً كيف حالك اليوم",
            selectedTarget = TranslationLanguage.AUTO,
            uiLanguage = AppLanguage.ARABIC,
            recent = listOf(TranslationLanguage.JAPANESE, TranslationLanguage.FRENCH),
            pinned = listOf(TranslationLanguage.SPANISH, TranslationLanguage.GERMAN),
        )
        assertEquals(TranslationLanguage.ENGLISH, ordered[0])
        assertEquals(TranslationLanguage.ARABIC, ordered[1])
        assertEquals(TranslationLanguage.JAPANESE, ordered[2])
        assertEquals(TranslationLanguage.FRENCH, ordered[3])
        assertEquals(TranslationLanguage.SPANISH, ordered[4])
        assertFalse(ordered.contains(TranslationLanguage.AUTO))
    }

    @Test
    fun smartLanguageOrder_englishInputPrioritizesArabic() {
        val ordered = SmartLanguageOrder.orderedForStrip(
            inputText = "Good morning everyone",
            selectedTarget = TranslationLanguage.SPANISH,
            uiLanguage = AppLanguage.ENGLISH,
            recent = emptyList(),
            pinned = TranslationLanguage.defaultPinned,
        )
        assertEquals(TranslationLanguage.ARABIC, ordered[0])
        assertEquals(TranslationLanguage.ENGLISH, ordered[1])
        assertEquals(TranslationLanguage.SPANISH, ordered[2])
    }

    @Test
    fun smartLanguageOrder_recordRecentDedupsAndCaps() {
        val r1 = SmartLanguageOrder.recordRecent(
            listOf(TranslationLanguage.FRENCH, TranslationLanguage.SPANISH),
            TranslationLanguage.SPANISH,
            maxItems = 3,
        )
        assertEquals(listOf(TranslationLanguage.SPANISH, TranslationLanguage.FRENCH), r1)

        val r2 = SmartLanguageOrder.recordRecent(
            listOf(
                TranslationLanguage.FRENCH,
                TranslationLanguage.SPANISH,
                TranslationLanguage.GERMAN,
            ),
            TranslationLanguage.ITALIAN,
            maxItems = 3,
        )
        assertEquals(
            listOf(TranslationLanguage.ITALIAN, TranslationLanguage.FRENCH, TranslationLanguage.SPANISH),
            r2,
        )
    }

    @Test
    fun glossaryParser_parsesCsvTsvJsonAndRoundTrips() {
        val csv = """
            term,definition,category,example
            API,"Application Programming Interface, standard",Tech,"Call the REST API"
            SDK,Software Development Kit,Tech,
        """.trimIndent()
        val parsed = GlossaryParser.parse(csv, "csv")
        assertEquals(2, parsed.size)
        assertEquals("Application Programming Interface, standard", parsed[0].definition)

        val exported = GlossaryParser.exportCsv(parsed)
        val reParsed = GlossaryParser.parse(exported, "csv")
        assertEquals(2, reParsed.size)
        assertEquals("SDK", reParsed[1].term)

        val tsv = "term\tdef\nLLM\tLarge Language Model"
        assertEquals(1, GlossaryParser.parse(tsv, "tsv").size)

        val json = """[{"term":"Rital","definition":"AI translator","category":"App"}]"""
        val jsonHit = GlossaryParser.lookup("rit", GlossaryParser.parse(json, "json"))
        assertNotNull(jsonHit)
        assertEquals("Rital", jsonHit?.word)
    }

    @Test
    fun jsonPathExtraction_andExtensionUrlFormatting() {
        val raw = """{"data":{"items":[{"text":"مرحبا"},{"text":"أهلا"}]}}"""
        assertEquals("مرحبا", DictionaryAndReferenceService.extractJSONPath("data.items.0.text", raw))
        assertEquals("أهلا", DictionaryAndReferenceService.extractJSONPath("data.items.1.text", raw))

        val ext = ExternalExtension(
            name = "Test",
            endpoint = "https://example.com/search?q={text}",
        )
        val url = DictionaryAndReferenceService.formatExtensionUrl(ext, "hello world")
        assertTrue(url.contains("hello%20world"))
    }

    @Test
    fun smartParagraphExtractor_selectsParagraphByDropPositionAndEdgeZone() {
        assertTrue(SmartParagraphExtractor.isPointInEdgeDockZone(10f, 1080f, 120f))
        assertTrue(SmartParagraphExtractor.isPointInEdgeDockZone(1020f, 1080f, 120f))
        assertFalse(SmartParagraphExtractor.isPointInEdgeDockZone(540f, 1080f, 120f))

        val multi = """
            First paragraph with introductory text.

            Second paragraph right in the middle of the screen.

            Third paragraph at the bottom.
        """.trimIndent()
        assertEquals("First paragraph with introductory text.", SmartParagraphExtractor.extractParagraph(multi, 0.08f))
        assertEquals("Second paragraph right in the middle of the screen.", SmartParagraphExtractor.extractParagraph(multi, 0.50f))
        assertEquals("Third paragraph at the bottom.", SmartParagraphExtractor.extractParagraph(multi, 0.92f))

        assertTrue(SmartParagraphExtractor.isMeaningfulText("مرحبا"))
        assertFalse(SmartParagraphExtractor.isMeaningfulText("•••"))
        assertEquals("", SmartParagraphExtractor.extractParagraph("   \n\n  ", 0.5f))
    }

    @Test
    fun glossaryParser_rfc4180MultilineCsvRoundTrip() {
        val csv = "term,definition,category,example\r\n" +
            "\"API\",\"Line one\nLine two, with \"\"quotes\"\"\",Tech,\"Example line 1\r\nExample line 2\"\r\n" +
            "SDK,Single line,Tech,"
        val parsed = GlossaryParser.parse(csv, "csv")
        assertEquals(2, parsed.size)
        assertEquals("API", parsed[0].term)
        assertEquals("Line one\nLine two, with \"quotes\"", parsed[0].definition)
        assertEquals("Example line 1\nExample line 2", parsed[0].example)

        val exported = GlossaryParser.exportCsv(parsed)
        val roundTripped = GlossaryParser.parse(exported, "csv")
        assertEquals(2, roundTripped.size)
        assertEquals(parsed[0].definition, roundTripped[0].definition)
        assertEquals(parsed[0].example, roundTripped[0].example)
    }

    @Test
    fun extensionParser_acceptsObjectAndArrayMintsFreshUuidAndRejectsSsrf() {
        val singleObj = """
            {
              "id": "A0100000-0000-0000-0000-000000000001",
              "name": "Safe API",
              "kind": "jsonAPI",
              "endpoint": "https://api.example.com/search?q={text}"
            }
        """.trimIndent()
        val parsedObj = GlossaryAndExtensionStore.parseExtensionFile(singleObj)
        assertNotNull(parsedObj)
        assertNotEquals("A0100000-0000-0000-0000-000000000001", parsedObj!!.id)

        val macArray = """
            [
              {"id": "A0100000-0000-0000-0000-000000000001", "name": "Ext One", "kind": "jsonAPI", "endpoint": "https://api.example.com/1?q={text}"},
              {"id": "A0100000-0000-0000-0000-000000000002", "name": "Ext Two", "kind": "urlTemplate", "endpoint": "https://api.example.com/2?q={text}"}
            ]
        """.trimIndent()
        val firstFromArr = GlossaryAndExtensionStore.parseExtensionFile(macArray)
        assertNotNull(firstFromArr)
        assertEquals("Ext One", firstFromArr!!.name)
        assertNotEquals("A0100000-0000-0000-0000-000000000001", firstFromArr.id)

        val allFromArr = GlossaryAndExtensionStore.parseExtensionFiles(macArray)
        assertEquals(2, allFromArr.size)
        assertNotEquals(allFromArr[0].id, allFromArr[1].id)

        listOf(
            "http://evil.example/api?q={text}",
            "file:///etc/hosts",
            "https://127.0.0.1:8080/api",
            "http://127.0.0.1:11434/api",
            "http://localhost:5000/api",
            "https://localhost/api",
            "http://[::1]:11434/api",
            "https://[::1]/api",
            "http://169.254.169.254/latest/meta-data/",
            "http://evil.example?@localhost",
            "http://evil.example\\@localhost",
        ).forEach { badUrl ->
            val badJson = """{"name":"Bad","kind":"jsonAPI","endpoint":"$badUrl"}"""
            assertNull(badUrl, GlossaryAndExtensionStore.parseExtensionFile(badJson))
        }
    }
}
