package com.ritalai.app.core

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.SSEStyle
import com.ritalai.app.core.model.SmartContextKind
import com.ritalai.app.core.model.TextDirection
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.service.AIRequestBuilder
import com.ritalai.app.core.service.AIRequestException
import com.ritalai.app.core.service.FreeTranslationService
import com.ritalai.app.core.service.ModelCatalogService
import com.ritalai.app.core.service.PromptBuilder
import com.ritalai.app.core.service.SSEParseResult
import com.ritalai.app.core.service.SSEParser
import com.ritalai.app.core.service.SemVerComparator
import com.ritalai.app.core.service.SmartContextDetector
import com.ritalai.app.core.service.UpdateService
import kotlinx.coroutines.runBlocking
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CoreServicesTest {

    @Test
    fun languageDetector_handlesArabicAndEnglish() {
        assertTrue(LanguageDetector.containsMostlyArabic("مرحباً بالعالم"))
        assertFalse(LanguageDetector.containsMostlyArabic("Hello world"))
        assertEquals(TextDirection.RTL, LanguageDetector.writingDirection("السلام عليكم", AppLanguage.ENGLISH))
        assertEquals(TextDirection.LTR, LanguageDetector.writingDirection("Good morning", AppLanguage.ARABIC))
    }

    @Test
    fun promptBuilder_translateAutoAndCustomInstruction() {
        val enToAr = PromptBuilder.build(
            action = WritingAction.TRANSLATE,
            inputText = "Hello world",
            targetLanguage = TranslationLanguage.AUTO,
        )
        assertTrue(enToAr.systemPrompt.contains("Arabic"))

        val arToEn = PromptBuilder.build(
            action = WritingAction.TRANSLATE,
            inputText = "مرحباً",
            targetLanguage = TranslationLanguage.AUTO,
        )
        assertTrue(arToEn.systemPrompt.contains("English"))

        val custom = PromptBuilder.build(
            action = WritingAction.TRANSLATE,
            inputText = "Hi",
            targetLanguage = TranslationLanguage.FRENCH,
            customInstruction = "Translate formally into {language}.",
        )
        assertEquals("Translate formally into French.", custom.systemPrompt)
    }

    @Test(expected = AIRequestException.MissingAPIKey::class)
    fun aiRequestBuilder_rejectsMissingKeyForCloudProvider() {
        AIRequestBuilder.makeStreamingRequest(
            provider = AIProvider.OPENAI,
            model = "gpt-6-luna",
            apiKey = "",
            baseURL = AIProvider.OPENAI.defaultBaseURL,
            systemPrompt = "sys",
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi")),
        )
    }

    @Test
    fun aiRequestBuilder_setsExpectedHeaders() {
        val gemini = AIRequestBuilder.makeStreamingRequest(
            provider = AIProvider.GEMINI,
            model = "gemini-3.6-flash",
            apiKey = "test-key",
            baseURL = AIProvider.GEMINI.defaultBaseURL,
            systemPrompt = "Translate",
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hello")),
            isFastTask = true,
        )
        assertEquals("test-key", gemini.header("x-goog-api-key"))
        assertTrue(gemini.url.toString().contains("streamGenerateContent?alt=sse"))

        val or = AIRequestBuilder.makeStreamingRequest(
            provider = AIProvider.OPENROUTER,
            model = "google/gemma-4-31b-it:free",
            apiKey = "or-key",
            baseURL = AIProvider.OPENROUTER.defaultBaseURL,
            systemPrompt = "",
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi")),
        )
        assertEquals("Bearer or-key", or.header("Authorization"))
        assertEquals("RitalAI-Android", or.header("X-Title"))

        val claude = AIRequestBuilder.makeStreamingRequest(
            provider = AIProvider.ANTHROPIC,
            model = "claude-haiku-4-5",
            apiKey = "ant-key",
            baseURL = AIProvider.ANTHROPIC.defaultBaseURL,
            systemPrompt = "sys",
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi")),
        )
        assertEquals("ant-key", claude.header("x-api-key"))
        assertEquals("2023-06-01", claude.header("anthropic-version"))
    }

    @Test
    fun sseParser_parsesAllThreeStyles() {
        assertEquals(
            SSEParseResult.Delta("Hi"),
            SSEParser.parseLine("""data: {"choices":[{"delta":{"content":"Hi"}}]}""", SSEStyle.OPENAI_COMPATIBLE),
        )
        assertEquals(
            SSEParseResult.Done,
            SSEParser.parseLine("data: [DONE]", SSEStyle.OPENAI_COMPATIBLE),
        )
        assertEquals(
            SSEParseResult.Delta("مرحباً"),
            SSEParser.parseLine("""data: {"candidates":[{"content":{"parts":[{"text":"internal thought","thought":true},{"text":"مرحباً"}]}}]}""", SSEStyle.GEMINI),
        )
        assertEquals(
            SSEParseResult.Reasoning,
            SSEParser.parseLine("""data: {"candidates":[{"content":{"parts":[{"text":"only thought","thought":true}]}}]}""", SSEStyle.GEMINI),
        )
        assertEquals(
            SSEParseResult.Delta("Hey"),
            SSEParser.parseLine("""data: {"type":"content_block_delta","delta":{"text":"Hey"}}""", SSEStyle.ANTHROPIC),
        )
        assertEquals(
            SSEParseResult.Done,
            SSEParser.parseLine("""data: {"type":"message_stop"}""", SSEStyle.ANTHROPIC),
        )
    }

    @Test
    fun freeTranslationParsers_handleExpectedShapes() {
        assertEquals("مرحباً", FreeTranslationService.parseGoogleClients5Response("""[["مرحباً","en"]]"""))
        assertEquals("مرحباً", FreeTranslationService.parseGoogleClients5Response("""["مرحباً","en"]"""))
        assertEquals("Hello world", FreeTranslationService.parseGoogleGTXResponse("""[[["Hello ","مرحبا"],["world","عالم"]]]"""))
        assertEquals(
            """It's "good" & fast""",
            FreeTranslationService.parseMyMemoryResponse("""{"responseStatus":200,"responseData":{"translatedText":"It&#39;s &quot;good&quot; &amp; fast"}}"""),
        )
        try {
            FreeTranslationService.parseMyMemoryResponse("""{"responseStatus":"403","responseDetails":"Limit exceeded"}""")
            assertTrue("Expected HttpError for string responseStatus 403", false)
        } catch (e: com.ritalai.app.core.service.FreeTranslationException.HttpError) {
            assertEquals(403, e.code)
        }
        assertEquals("Bonjour", FreeTranslationService.parseLibreTranslateResponse("""{"translatedText":"Bonjour"}"""))

        val chunks = FreeTranslationService.chunkText("word ".repeat(200), maxLength = 120)
        assertTrue(chunks.size > 1)
        assertTrue(chunks.all { it.length <= 120 })
    }

    @Test
    fun smartContextDetector_detectsConvertersAndIgnoresDates() {
        val hex = SmartContextDetector.detect("#22d3ee", AppLanguage.ENGLISH)
        assertTrue(hex?.kind is SmartContextKind.HexColor)
        val deepMath = "(".repeat(80) + "1" + ")".repeat(80)
        assertNull(SmartContextDetector.detect(deepMath, AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("010-1234-5678", AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("22-12-2026", AppLanguage.ENGLISH))

        val temp = SmartContextDetector.detect("100 C", AppLanguage.ARABIC)
        assertEquals("100°C = 212°F", temp?.formattedResult)

        val unit = SmartContextDetector.detect("10 km", AppLanguage.ENGLISH)
        assertNotNull(unit)

        val curr = SmartContextDetector.detect("$100", AppLanguage.ARABIC)
        assertTrue(curr?.kind is SmartContextKind.Currency)

        val math = SmartContextDetector.detect("(12 + 8) * 3", AppLanguage.ARABIC)
        assertEquals("60", math?.formattedResult)

        val json = SmartContextDetector.detect("""{"a":1,"b":2}""", AppLanguage.ENGLISH)
        assertTrue(json?.kind is SmartContextKind.FormattedJSON)

        assertNull(SmartContextDetector.detect("2026-12-22", AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("2026/12/26", AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("24/7", AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("120/80", AppLanguage.ENGLISH))
        assertNull(SmartContextDetector.detect("-42", AppLanguage.ENGLISH))

        val sub = SmartContextDetector.detect("100 - 20 - 30", AppLanguage.ENGLISH)
        assertEquals("50", sub?.formattedResult)
    }

    @Test
    fun modelCatalog_filtersAndRanksModels() {
        val raw = """
            {"models":[
              {"name":"models/text-embedding-004","supportedGenerationMethods":["embedContent"]},
              {"name":"models/gemini-3.6-flash","displayName":"Gemini 3.6 Flash","supportedGenerationMethods":["generateContent"]},
              {"name":"models/gemini-4-neon","displayName":"Gemini 4 Neon","supportedGenerationMethods":["generateContent"]}
            ]}
        """.trimIndent()
        val parsed = ModelCatalogService.parseModelsResponse(raw, AIProvider.GEMINI, preferred = emptyList())
        assertEquals(2, parsed.size)
        assertEquals("gemini-4-neon", parsed.first().id)
        val ranked = ModelCatalogService.parseModelsResponse(raw, AIProvider.GEMINI, preferred = listOf("gemini-3.6-flash"))
        assertEquals("gemini-3.6-flash", ranked.first().id)
    }

    @Test
    fun updateService_comparesSemVerAndExtractsApkAsset() {
        assertTrue(SemVerComparator.isNewer("v1.0.4", "1.0.3"))
        assertFalse(SemVerComparator.isNewer("1.0.3", "1.0.3"))
        assertFalse(SemVerComparator.isNewer("1.0.2", "1.0.3"))

        val json = """
            {
              "tag_name": "v1.0.4",
              "name": "RitalAI 1.0.4",
              "body": "Android release",
              "html_url": "https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4",
              "assets": [
                {"name": "RitalAI-1.0.4.dmg", "browser_download_url": "https://example.com/a.dmg"},
                {"name": "RitalAI-1.0.4.apk", "browser_download_url": "https://example.com/a.apk"}
              ]
            }
        """.trimIndent()
        val info = UpdateService.parseReleaseJSON(json)
        assertEquals("1.0.4", info.version)
        assertEquals("https://example.com/a.apk", info.apkDownloadUrl)
        assertEquals("RitalAI-1.0.4.apk", info.apkFileName)

        val splitJson = """
            {
              "tag_name": "v1.0.4",
              "name": "RitalAI 1.0.4",
              "body": "Android split APKs",
              "html_url": "https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4",
              "assets": [
                {"name": "RitalAI-1.0.4-armeabi-v7a.apk", "browser_download_url": "https://example.com/v7a.apk"},
                {"name": "RitalAI-1.0.4-arm64-v8a.apk", "browser_download_url": "https://example.com/arm64.apk"}
              ]
            }
        """.trimIndent()
        val arm64Info = UpdateService.parseReleaseJSON(splitJson, preferredAbis = listOf("arm64-v8a", "armeabi-v7a"))
        assertEquals("RitalAI-1.0.4-arm64-v8a.apk", arm64Info.apkFileName)
        assertEquals("https://example.com/arm64.apk", arm64Info.apkDownloadUrl)

        val v7aInfo = UpdateService.parseReleaseJSON(splitJson, preferredAbis = listOf("armeabi-v7a"))
        assertEquals("RitalAI-1.0.4-armeabi-v7a.apk", v7aInfo.apkFileName)
        assertEquals("https://example.com/v7a.apk", v7aInfo.apkDownloadUrl)

        val fallbackInfo = UpdateService.parseReleaseJSON(json, preferredAbis = listOf("arm64-v8a"))
        assertEquals("RitalAI-1.0.4.apk", fallbackInfo.apkFileName)
    }

    @Test
    fun languageDetector_detectsScriptsAndLatinLanguages() {
        assertEquals("ja", LanguageDetector.detectSourceISO("こんにちは世界"))
        assertEquals("ko", LanguageDetector.detectSourceISO("안녕하세요"))
        assertEquals("zh-CN", LanguageDetector.detectSourceISO("中文测试"))
        assertEquals("fa", LanguageDetector.detectSourceISO("سلام دنیا، چطور هستید؟"))
        assertEquals("ur", LanguageDetector.detectSourceISO("ہیلو دنیا"))
        assertEquals("ar", LanguageDetector.detectSourceISO("مرحباً بالعالم"))
        assertEquals("fr", LanguageDetector.detectSourceISO("Bonjour tout le monde, comment allez-vous?"))
        assertEquals("de", LanguageDetector.detectSourceISO("Guten Morgen, ich bin nicht müde und das ist gut"))
        assertEquals("es", LanguageDetector.detectSourceISO("Hola, ¿cómo estás? Muchas gracias por todo"))
        assertEquals("tr", LanguageDetector.detectSourceISO("Merhaba, bu nasıl bir şey? Çok güzel"))
        assertEquals("en", LanguageDetector.detectSourceISO("Hello world from Android"))
        assertTrue(FreeTranslationService.sameLanguage("zh-CN", "zh"))
        assertFalse(FreeTranslationService.sameLanguage("en", "ar"))
    }

    @Test
    fun sseParser_reportsGeminiBlockReasons() {
        val blocked = SSEParser.parseLine("""data: {"promptFeedback":{"blockReason":"SAFETY"}}""", SSEStyle.GEMINI)
        assertTrue(blocked is SSEParseResult.Error)

        val finishBlocked = SSEParser.parseLine("""data: {"candidates":[{"finishReason":"PROHIBITED_CONTENT"}]}""", SSEStyle.GEMINI)
        assertTrue(finishBlocked is SSEParseResult.Error)

        val normalStop = SSEParser.parseLine("""data: {"candidates":[{"finishReason":"STOP"}]}""", SSEStyle.GEMINI)
        assertEquals(SSEParseResult.Ignore, normalStop)
    }

    @Test
    fun freeTranslation_chunksByUtf8BytesAndPreservesParagraphs() {
        val arabic = "مرحبا بالعالم هذا نص عربي طويل للاختبار ".repeat(30)
        val chunks = FreeTranslationService.chunkTextByBytes(arabic, maxBytes = 450)
        assertTrue(chunks.size > 1)
        assertTrue(chunks.all { it.text.toByteArray(Charsets.UTF_8).size <= 450 })
        assertTrue(chunks.all { it.text.isNotBlank() })
        assertTrue(chunks.last().separatorAfter.isEmpty())

        val paragraphs = FreeTranslationService.chunkTextByBytes("First paragraph\n\nSecond paragraph", maxBytes = 450)
        val rebuilt = paragraphs.joinToString("") { it.text + it.separatorAfter }
        assertEquals("First paragraph\n\nSecond paragraph", rebuilt)
    }

    @Test
    fun aiRequestBuilder_requiresHttpsForRemoteHostsOnly() {
        try {
            AIRequestBuilder.makeStreamingRequest(
                provider = AIProvider.OPENAI,
                model = "gpt-6-luna",
                apiKey = "k",
                baseURL = "http://example.com/v1",
                systemPrompt = "sys",
                messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi")),
            )
            assertTrue("Expected InvalidURL for plain HTTP remote host", false)
        } catch (_: AIRequestException.InvalidURL) {
            // expected
        }
        val local = AIRequestBuilder.makeStreamingRequest(
            provider = AIProvider.OLLAMA,
            model = "llama3",
            apiKey = "",
            baseURL = "http://localhost:11434/v1",
            systemPrompt = "",
            messages = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi")),
        )
        assertTrue(local.url.toString().startsWith("http://localhost:11434"))
        assertTrue(AIRequestBuilder.isLocalDevelopmentHost("10.0.2.2"))
        assertTrue(AIRequestBuilder.isAllowedServerUrl("http://10.0.2.2:11434/v1"))
        assertFalse(AIRequestBuilder.isAllowedServerUrl("https://[::ffff:169.254.169.254]/"))
        assertFalse(AIRequestBuilder.isAllowedServerUrl("https://metadata.google.internal/"))
    }

    @Test
    fun updateService_extractsSha256DigestWhenPresent() {
        val json = """
            {
              "tag_name": "v1.2.0",
              "assets": [
                {
                  "name": "RitalAI-1.2.0-arm64-v8a.apk",
                  "browser_download_url": "https://github.com/Esl4mali/RitalAI/releases/download/v1.2.0/RitalAI-1.2.0-arm64-v8a.apk",
                  "digest": "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
                }
              ]
            }
        """.trimIndent()
        val info = UpdateService.parseReleaseJSON(json, preferredAbis = listOf("arm64-v8a"))
        assertEquals(
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
            info.apkSha256,
        )
    }

    @Test
    fun freeTranslation_doesNotShortCircuitShortForeignWordsOnGoogleDirect() = runBlocking {
        val requests = mutableListOf<Request>()
        val client = OkHttpClient.Builder()
            .addInterceptor(Interceptor { chain ->
                requests.add(chain.request())
                Response.Builder()
                    .request(chain.request())
                    .protocol(Protocol.HTTP_1_1)
                    .code(200)
                    .message("OK")
                    .body("""[["Hello","auto"]]""".toResponseBody("application/json".toMediaType()))
                    .build()
            })
            .build()
        val service = FreeTranslationService(client)

        val out = service.translate("Bonjour", TranslationEngine.GOOGLE_DIRECT, TranslationLanguage.ENGLISH, "")
        assertEquals("Hello", out)
        assertEquals(1, requests.size)
        assertEquals("clients5.google.com", requests.first().url.host)
        assertEquals("auto", requests.first().url.queryParameter("sl"))
        assertEquals("en", requests.first().url.queryParameter("tl"))

        val persianOut = service.translate("سلام دنیا", TranslationEngine.GOOGLE_DIRECT, TranslationLanguage.ARABIC, "")
        assertEquals("Hello", persianOut)
        assertEquals(2, requests.size)
    }

    @Test
    fun sseParser_preservesErrorCodeAndHandlesGeminiMaxTokens() {
        val err = SSEParser.parseLine(
            """data: {"error":{"code":429,"message":"Too many requests"}}""",
            SSEStyle.OPENAI_COMPATIBLE,
        )
        assertEquals(SSEParseResult.Error("Too many requests", code = 429), err)

        assertEquals(
            SSEParseResult.Done,
            SSEParser.parseLine("""data: {"candidates":[{"finishReason":"MAX_TOKENS"}]}""", SSEStyle.GEMINI),
        )
        assertEquals(
            SSEParseResult.Done,
            SSEParser.parseLine(
                """data: {"candidates":[{"content":{"parts":[]},"finishReason":"MAX_TOKENS"}]}""",
                SSEStyle.GEMINI,
            ),
        )
    }

    @Test
    fun modelCatalogService_ollamaTagsUrlPreservesV10Prefix() {
        assertEquals(
            "http://localhost:11434/v10/api/tags",
            ModelCatalogService.ollamaTagsUrl("http://localhost:11434/v10/v1"),
        )
        assertEquals(
            "http://localhost:11434/api/tags",
            ModelCatalogService.ollamaTagsUrl("http://localhost:11434/v1/"),
        )
        assertEquals(
            "http://localhost:11434/api/tags",
            ModelCatalogService.ollamaTagsUrl("http://localhost:11434"),
        )
    }
}
