package com.ritalai.app.core

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.ApiKeyDetector
import com.ritalai.app.core.model.AutoEntry
import com.ritalai.app.core.model.AutoSource
import com.ritalai.app.core.model.ChatMessage
import com.ritalai.app.core.model.ModelCatalog
import com.ritalai.app.core.model.ModelCatalogs
import com.ritalai.app.core.model.SSEStyle
import com.ritalai.app.core.service.AIErrorClassifier
import com.ritalai.app.core.service.AIErrorKind
import com.ritalai.app.core.service.AIRequestBuilder
import com.ritalai.app.core.service.AIService
import com.ritalai.app.core.service.AIServiceException
import com.ritalai.app.core.service.AutoFallback
import com.ritalai.app.core.service.KeyServer
import com.ritalai.app.core.service.OpenRouterAuth
import com.ritalai.app.core.service.SSEParseResult
import com.ritalai.app.core.service.SSEParser
import com.ritalai.app.core.service.TextReplaceMatcher
import com.ritalai.app.data.RitalSettings
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import java.net.SocketTimeoutException
import java.net.UnknownHostException

/** Covers the rules in `catalog/README.md`. No test here touches the network. */
class AIContractTest {
    private val first = AutoEntry(AutoSource.KILO, "first/free", reasoningEffort = "low")
    private val second = AutoEntry(AutoSource.KILO, "second/free")
    private val hello = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "hi"))

    private fun catalogJson(updated: String = "2026-12-23", schema: Int = 1) = """
        {"schema":$schema,"updated":"$updated",
         "auto":[{"source":"kilo","model":"a/free"},{"source":"elsewhere","model":"b/free"},{"source":"kilo","model":"bad id"}],
         "providers":{
           "gemini":{"default":"gemini-3.6-flash","suggested":["gemini-3.6-flash"],"retired":["gemini-2.5-flash"]},
           "openai":{"default":"gpt-6-luna","suggested":["gpt-6-luna"],"retired":["old-model"]},
           "anthropic":{"default":"claude-haiku-5-5","suggested":["claude-haiku-5-5"],"retired":[]},
           "openrouter":{"default":"google/gemma-4-31b-it:free","suggested":["google/gemma-4-31b-it:free"],"retired":[]},
           "deepseek":{"default":"deepseek-flash","suggested":["deepseek-flash"],"retired":[]},
           "xai":{"default":"grok-4.20-0309-non-reasoning","suggested":["grok-4.20-0309-non-reasoning"],"retired":[]},
           "groq":{"default":"openai/gpt-oss-20b","suggested":["openai/gpt-oss-20b"],"retired":[]},
           "mistral":{"default":"mistral-small-latest","suggested":["mistral-small-latest"],"retired":[]}
         }}
    """.trimIndent()

    // region Catalogue

    @Test
    fun bundledCatalogue_isUsable() {
        val catalog = ModelCatalog.parse(File("../../catalog/models.json").readText())
        assertNotNull(catalog)
        assertTrue(catalog!!.auto.isNotEmpty())
        AIProvider.entries.filter { it.requiresAPIKey }.forEach { provider ->
            val model = catalog.defaultModel(provider)
            assertTrue("${provider.rawValue} has no default", model.isNotEmpty())
            assertFalse(catalog.isRetired(provider, model))
        }
    }

    @Test
    fun catalogue_skipsUnknownSourcesAndBadIds() {
        val catalog = ModelCatalog.parse(catalogJson())!!
        assertEquals(listOf("a/free"), catalog.auto.map { it.model })
        assertNull(ModelCatalog.parse(catalogJson(schema = 2)))
        assertNull(ModelCatalog.parse("<html>"))
    }

    @Test
    fun catalogue_resolvesBlankAndRetiredOnly() {
        val catalog = ModelCatalog.parse(catalogJson())!!
        assertEquals("gpt-6-luna", catalog.resolve(AIProvider.OPENAI, null))
        assertEquals("gpt-6-luna", catalog.resolve(AIProvider.OPENAI, " "))
        assertEquals("gpt-6-luna", catalog.resolve(AIProvider.OPENAI, "old-model"))
        assertEquals("my-own-model", catalog.resolve(AIProvider.OPENAI, "my-own-model"))
    }

    @Test
    fun catalogue_ignoresCopyOlderThanBundled() {
        ModelCatalogs.installBundled(ModelCatalog.parse(catalogJson(updated = "2026-12-23"))!!)
        ModelCatalogs.installRefreshed(ModelCatalog.parse(catalogJson(updated = "2026-01-01"))!!)
        assertEquals("2026-12-23", ModelCatalogs.current.updated)
        ModelCatalogs.installRefreshed(ModelCatalog.parse(catalogJson(updated = "2027-01-01"))!!)
        assertEquals("2027-01-01", ModelCatalogs.current.updated)
        // Rejects downgrade against a newer already-installed remote catalogue.
        ModelCatalogs.installRefreshed(ModelCatalog.parse(catalogJson(updated = "2026-12-30"))!!)
        assertEquals("2027-01-01", ModelCatalogs.current.updated)
        ModelCatalogs.installBundled(ModelCatalog())
    }

    @Test
    fun catalogue_requiresAllEightProvidersAndValidatesModelIds() {
        val partial = """
            {"schema":1,"updated":"2026-12-26",
             "auto":[{"source":"kilo","model":"a/free"}],
             "providers":{"openai":{"default":"gpt-6-luna","suggested":["gpt-6-luna"],"retired":[]}}}
        """.trimIndent()
        assertNull(ModelCatalog.parse(partial))

        val catalog = ModelCatalog.parse(catalogJson())!!
        assertTrue(catalog.isRetired(AIProvider.GEMINI, "models/GEMINI-2.5-FLASH"))
        assertEquals("gemini-3.6-flash", catalog.resolve(AIProvider.GEMINI, "models/GEMINI-2.5-FLASH"))
        assertTrue(catalog.isRetired(AIProvider.OPENAI, "OLD-MODEL"))

        listOf("nvidia/nemotron-3.5-super-vl:free", "models/gemini-3.6-flash", "gpt-6-luna").forEach {
            assertTrue(it, ModelCatalog.isValidModelId(it))
        }
        listOf("", " ", "../v1/files?x=1", "model?foo=bar", "model#frag", "bad model").forEach {
            assertFalse(it, ModelCatalog.isValidModelId(it))
        }
    }

    @Test
    fun upgrade_movesOnlyKeylessUsersToAuto() {
        assertEquals(AIProvider.AUTO, AIProvider.afterUpgrade(null) { false })
        assertEquals(AIProvider.GEMINI, AIProvider.afterUpgrade(null) { it == AIProvider.GEMINI })
        assertEquals(AIProvider.AUTO, AIProvider.afterUpgrade("openai") { false })
        assertEquals(AIProvider.OLLAMA, AIProvider.afterUpgrade("ollama") { false })
        assertEquals(AIProvider.AUTO, AIProvider.entries.first())
    }

    @Test
    fun upgrade_keepsTheProviderWhileKeysAreUnreadable() {
        assertEquals(AIProvider.OPENAI, AIProvider.afterUpgrade("openai", canReadKeys = false) { false })
        assertEquals(AIProvider.GEMINI, AIProvider.afterUpgrade(null, canReadKeys = false) { false })
    }

    @Test
    fun defaultModel_replacesTheChoiceOfThatProviderOnly() {
        val saved = RitalSettings(
            selectedProvider = AIProvider.OPENAI,
            modelByProvider = mapOf("openai" to "missing-model", "groq" to "kept"),
            activeSavedModelId = "profile",
        )
        val replaced = saved.withDefaultModel(AIProvider.OPENAI)
        assertEquals(mapOf("openai" to "", "groq" to "kept"), replaced.modelByProvider)
        assertNull(replaced.activeSavedModelId)
        assertEquals("profile", saved.withDefaultModel(AIProvider.GROQ).activeSavedModelId)
    }

    @Test
    fun serverComparison_ignoresOnlySpelling() {
        val base = KeyServer.normalize("http://localhost:3001/v1")
        assertEquals(base, KeyServer.normalize(" HTTP://LocalHost:3001/v1/ "))
        listOf(
            "http://localhost:3002/v1", "https://localhost:3001/v1", "http://example.com:3001/v1",
            "http://localhost:3001/v2", "http://localhost:3001", "not a url", "",
        ).forEach { assertFalse(it, base == KeyServer.normalize(it)) }
    }

    @Test
    fun customKey_isUsableOnlyWithItsServer() {
        val savedFor = KeyServer.normalize("https://a.example/v1")
        for (provider in listOf(AIProvider.CUSTOM, AIProvider.OLLAMA)) {
            assertEquals("k", KeyServer.usableKey(provider, "k", savedFor, "https://A.example/v1/"))
            assertEquals("", KeyServer.usableKey(provider, "k", savedFor, "https://b.example/v1"))
            // Without a recorded server it goes nowhere.
            assertEquals("", KeyServer.usableKey(provider, "k", "", "https://a.example/v1"))
            assertEquals("", KeyServer.usableKey(provider, "k", "", ""))
        }
        assertEquals("k", KeyServer.usableKey(AIProvider.OPENAI, "k", "", AIProvider.OPENAI.defaultBaseURL))
    }

    @Test
    fun olderKey_getsTheConfiguredServerOnce() {
        assertEquals("https://a.example/v1", KeyServer.serverForOlderKey("k", "", "https://a.example/v1/"))
        assertNull(KeyServer.serverForOlderKey("k", "https://a.example/v1", "https://b.example/v1"))
        assertNull(KeyServer.serverForOlderKey("", "", "https://a.example/v1"))
    }

    @Test
    fun firstToken_isPatientWithLocalServersOnly() {
        val limit = AIService.Companion::firstTokenLimitMs
        assertEquals(120_000L, limit(AIProvider.OLLAMA, "http://192.168.1.5:11434/v1"))
        listOf("http://localhost:3001/v1", "http://127.0.0.1:8080", "http://[::1]:8080/v1").forEach {
            assertEquals(it, 120_000L, limit(AIProvider.CUSTOM, it))
        }
        assertEquals(25_000L, limit(AIProvider.CUSTOM, "https://127.0.0.1.example.com/v1"))
        assertEquals(25_000L, limit(AIProvider.CUSTOM, "not a url"))
        assertEquals(25_000L, limit(AIProvider.OPENAI, "http://localhost"))
    }

    // endregion
    // region Pure helpers

    @Test
    fun keyDetector_usesDocumentedPrefixes() {
        assertEquals(AIProvider.OPENROUTER, ApiKeyDetector.detect(" sk-or-v1-abc "))
        assertEquals(AIProvider.ANTHROPIC, ApiKeyDetector.detect("sk-ant-abc"))
        assertEquals(AIProvider.OPENAI, ApiKeyDetector.detect("sk-proj-abc"))
        assertEquals(AIProvider.GROQ, ApiKeyDetector.detect("gsk_abc"))
        assertEquals(AIProvider.GEMINI, ApiKeyDetector.detect("AIzaabc"))
        assertEquals(AIProvider.XAI, ApiKeyDetector.detect("xai-abc"))
        assertEquals(AIProvider.CUSTOM, ApiKeyDetector.detect("freellmapi-abc"))
        assertNull(ApiKeyDetector.detect("sk-abc"))
    }

    @Test
    fun pkce_matchesRfc7636AndPasteCodeFlow() {
        assertEquals(
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
            OpenRouterAuth.challengeFor("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
        )
        val verifier = OpenRouterAuth.newVerifier()
        assertTrue(verifier.length in 43..128)
        assertFalse(verifier == OpenRouterAuth.newVerifier())
        val url = OpenRouterAuth.authorizationUrl(verifier)
        assertFalse("callback_url" in url)
        assertFalse("The verifier must stay on the device", verifier in url)
        assertEquals("abc", OpenRouterAuth.cleanCode(" abc\n"))
        assertEquals("abc", OpenRouterAuth.cleanCode("https://example.com/?code=abc&x=1"))
        assertEquals("sk-or-1", OpenRouterAuth.parseKey("""{"key":"sk-or-1"}"""))
        assertNull(OpenRouterAuth.parseKey("""{"error":"no"}"""))
    }

    @Test
    fun errors_areClassified() {
        assertEquals(AIErrorKind.BAD_KEY, AIErrorClassifier.classifyHttp(401, ""))
        assertEquals(AIErrorKind.BAD_KEY, AIErrorClassifier.classifyHttp(403, ""))
        assertEquals(AIErrorKind.NO_CREDIT, AIErrorClassifier.classifyHttp(402, ""))
        assertEquals(AIErrorKind.RATE_LIMIT, AIErrorClassifier.classifyHttp(429, ""))
        assertEquals(AIErrorKind.MODEL_UNAVAILABLE, AIErrorClassifier.classifyHttp(404, ""))
        assertEquals(AIErrorKind.MODEL_UNAVAILABLE, AIErrorClassifier.classifyHttp(400, "gpt-x does not exist", "gpt-x"))
        assertEquals(AIErrorKind.UNKNOWN, AIErrorClassifier.classifyHttp(400, "messages is empty", "gpt-x"))
        assertEquals(AIErrorKind.SERVER, AIErrorClassifier.classifyHttp(503, ""))
        assertEquals(AIErrorKind.TIMEOUT, AIErrorClassifier.classifyNetwork(SocketTimeoutException()))
        assertEquals(AIErrorKind.OFFLINE, AIErrorClassifier.classifyNetwork(UnknownHostException()))
    }

    @Test
    fun replaceMatcher_toleratesWhitespaceButNeverGuesses() {
        assertEquals("a X d", TextReplaceMatcher.replace("a b c d", "b c", "X"))
        assertEquals("a \$1 d", TextReplaceMatcher.replace("a b\n\n c d", "b c", "\$1"))
        assertNull(TextReplaceMatcher.replace("something else", "b c", "X"))
        assertNull(TextReplaceMatcher.replace("text", "  ", "X"))
    }

    @Test
    fun sseParser_reportsReasoningAsSignOfLife() {
        assertEquals(
            SSEParseResult.Reasoning,
            SSEParser.parseLine("""data: {"choices":[{"delta":{"content":"","reasoning":"hm"}}]}""", SSEStyle.OPENAI_COMPATIBLE),
        )
        assertEquals(
            SSEParseResult.Reasoning,
            SSEParser.parseLine("""data: {"type":"content_block_delta","delta":{"thinking":"hm"}}""", SSEStyle.ANTHROPIC),
        )
    }

    // endregion
    // region Fallback state

    @Test
    fun fallback_honoursRetryAfterWithinLimits() {
        var now = 0L
        val state = AutoFallback { now }
        state.recordFailure(first, 429, retryAfterSeconds = null)
        state.recordFailure(second, 429, retryAfterSeconds = 999_999)
        assertTrue(state.candidates(listOf(first, second)).isEmpty())
        now = 60_000
        assertEquals(listOf(first), state.candidates(listOf(first, second)))
        now = 24L * 60 * 60 * 1000
        assertEquals(listOf(first, second), state.candidates(listOf(first, second)))
    }

    @Test
    fun fallback_skipsBrokenEntriesForTheSession() {
        var now = 0L
        val state = AutoFallback { now }
        state.recordFailure(first, 404)
        state.recordFailure(second, 503)
        now = Long.MAX_VALUE / 2
        assertEquals(listOf(second), state.candidates(listOf(first, second)))
        assertTrue(AutoFallback.shouldTryNext(401))
        assertTrue(AutoFallback.shouldTryNext(402))
        assertTrue(AutoFallback.shouldTryNext(403))
        assertTrue(AutoFallback.shouldTryNext(404))
        state.recordFailure(second, 402)
        assertTrue(state.candidates(listOf(first, second)).isEmpty())
        assertEquals(AIErrorKind.OFFLINE, AutoFallback.summarize(listOf(AIErrorKind.OFFLINE)))
        assertEquals(AIErrorKind.FREE_EXHAUSTED, AutoFallback.summarize(emptyList()))
        assertEquals(
            AIErrorKind.FREE_UNAVAILABLE,
            AutoFallback.summarize(listOf(AIErrorKind.RATE_LIMIT, AIErrorKind.BAD_KEY)),
        )
    }

    @Test
    fun fallback_demotesTransientFailuresBehindHealthyEntries() {
        var now = 0L
        val state = AutoFallback { now }
        state.recordFailure(first, 503)
        assertEquals(listOf(second, first), state.candidates(listOf(first, second)))
        state.recordFailure(second, 0)
        assertEquals(listOf(first, second), state.candidates(listOf(first, second)))
        now = 90_000L
        assertEquals(listOf(first, second), state.candidates(listOf(first, second)))
    }

    // endregion
    // region Requests

    private fun bodyFor(provider: AIProvider, model: String, omitTuning: Boolean = false): JSONObject {
        val request = AIRequestBuilder.makeStreamingRequest(
            provider = provider,
            model = model,
            apiKey = "k",
            baseURL = provider.defaultBaseURL,
            systemPrompt = "",
            messages = hello,
            isFastTask = true,
            omitTuning = omitTuning,
        )
        return JSONObject(request.bodyText())
    }

    private fun Request.bodyText(): String = Buffer().also { body!!.writeTo(it) }.readUtf8()

    @Test
    fun fastTasks_tuneOnlyWhereSupported() {
        val gpt = bodyFor(AIProvider.OPENAI, "gpt-6-luna")
        assertEquals("low", gpt.getString("reasoning_effort"))
        assertFalse(gpt.has("temperature"))
        val oss = bodyFor(AIProvider.GROQ, "openai/gpt-oss-20b")
        assertEquals("low", oss.getString("reasoning_effort"))
        assertTrue(oss.has("temperature"))
        assertFalse(bodyFor(AIProvider.OPENAI, "o3-mini").has("temperature"))
        assertFalse(bodyFor(AIProvider.MISTRAL, "mistral-small").has("reasoning_effort"))
        assertFalse(bodyFor(AIProvider.OPENAI, "gpt-6-luna", omitTuning = true).has("reasoning_effort"))
    }

    private class FakeServer(private val answers: List<Triple<Int, String, String?>>) : Interceptor {
        val requests = mutableListOf<Request>()

        override fun intercept(chain: Interceptor.Chain): Response {
            val (code, body, retryAfter) = answers[requests.size]
            requests.add(chain.request())
            return Response.Builder()
                .request(chain.request())
                .protocol(Protocol.HTTP_1_1)
                .code(code)
                .message("test")
                .apply { if (retryAfter != null) header("Retry-After", retryAfter) }
                .body(body.toResponseBody("text/event-stream".toMediaType()))
                .build()
        }
    }

    private val okBody = "data: {\"choices\":[{\"delta\":{\"content\":\"OK\"}}]}\n\ndata: [DONE]\n\n"

    private fun service(server: FakeServer, catalog: ModelCatalog = ModelCatalog(auto = listOf(first, second))) =
        AIService(OkHttpClient.Builder().addInterceptor(server).build(), AutoFallback { 0L }) { catalog }

    private suspend fun AIService.auto(consent: Boolean, messages: List<ChatMessage> = hello): List<String> =
        stream(AIProvider.AUTO, "", "secret", "", "", messages, freeSourceConsent = consent).toList()

    private fun kindOf(block: suspend () -> Unit): AIErrorKind = runBlocking {
        try {
            block()
            fail("Expected AIServiceException")
            AIErrorKind.UNKNOWN
        } catch (e: AIServiceException) {
            e.kind
        }
    }

    @Test
    fun auto_sendsNothingBeforeConsent() {
        val server = FakeServer(emptyList())
        val service = service(server)
        assertEquals(AIErrorKind.CONSENT_REQUIRED, kindOf { service.auto(consent = false) })
        assertEquals(AIErrorKind.CONSENT_REQUIRED, kindOf { service.testConnection(AIProvider.AUTO, "", "", "") })
        assertTrue(server.requests.isEmpty())
    }

    @Test
    fun auto_fallsBackAnonymously() = runBlocking {
        val server = FakeServer(listOf(Triple(429, "{}", "30"), Triple(200, okBody, null)))
        assertEquals(listOf("OK"), service(server).auto(consent = true))
        assertEquals(2, server.requests.size)
        server.requests.forEach {
            assertNull(it.header("Authorization"))
            assertNull(it.header("X-Title"))
            assertEquals("ai-gateway.kilo.ai", it.url.host)
        }
        assertEquals("low", JSONObject(server.requests.first().bodyText()).getString("reasoning_effort"))
    }

    @Test
    fun auto_reportsExhaustionAndRefusesImages() {
        val server = FakeServer(listOf(Triple(429, "{}", null), Triple(429, "{}", null)))
        val service = service(server)
        assertEquals(AIErrorKind.FREE_EXHAUSTED, kindOf { service.auto(consent = true) })
        // Both are resting now, so nothing more is sent.
        assertEquals(AIErrorKind.FREE_EXHAUSTED, kindOf { service.auto(consent = true) })
        assertEquals(2, server.requests.size)
        val image = listOf(ChatMessage(role = ChatMessage.Role.USER, text = "x", imageBase64 = "AAAA"))
        assertEquals(AIErrorKind.IMAGE_UNSUPPORTED, kindOf { service.auto(consent = true, messages = image) })
    }

    @Test
    fun auto_blamesTheTextWhenEveryEntryAnswers400() = runBlocking {
        val server = FakeServer(
            listOf(
                Triple(400, "{}", null), Triple(400, "{}", null),
                Triple(400, "{}", null), Triple(200, okBody, null),
                Triple(200, okBody, null),
            )
        )
        val service = service(server)
        assertEquals(AIErrorKind.UNKNOWN, kindOf { service.auto(consent = true) })
        // Both are still tried, and only the one that refused what the other accepted is dropped.
        assertEquals(listOf("OK"), service.auto(consent = true))
        assertEquals(listOf("OK"), service.auto(consent = true))
        assertEquals(5, server.requests.size)
        assertEquals("second/free", JSONObject(server.requests.last().bodyText()).getString("model"))
    }

    @Test
    fun auto_neverReportsAWrongKeyAndFailsOverOn401_402_403() = runBlocking {
        for (status in listOf(401, 402, 403)) {
            val failAllServer = FakeServer(listOf(Triple(status, "{}", null), Triple(status, "{}", null)))
            assertEquals(AIErrorKind.FREE_UNAVAILABLE, kindOf { service(failAllServer).auto(consent = true) })

            val failoverServer = FakeServer(listOf(Triple(status, "{}", null), Triple(200, okBody, null)))
            assertEquals(listOf("OK"), service(failoverServer).auto(consent = true))
            assertEquals(2, failoverServer.requests.size)
        }
    }

    @Test
    fun auto_firstTokenTimeoutRetryAfterHttpDateAndSseErrorCode() = runBlocking {
        assertEquals(7_000L, AIService.AUTO_FIRST_TOKEN_MS)
        assertEquals(90L, AutoFallback.TRANSIENT_DEMOTE_S)

        assertEquals(120L, AIService.parseRetryAfterSeconds("120", nowEpochSeconds = 1_445_412_420L))
        assertEquals(
            60L,
            AIService.parseRetryAfterSeconds("Wed, 21 Oct 2015 07:28:00 GMT", nowEpochSeconds = 1_445_412_420L),
        )
        assertNull(AIService.parseRetryAfterSeconds("", nowEpochSeconds = 1_445_412_420L))
        assertNull(AIService.parseRetryAfterSeconds("-5", nowEpochSeconds = 1_445_412_420L))
        assertNull(AIService.parseRetryAfterSeconds("not-a-date", nowEpochSeconds = 1_445_412_420L))

        val sse429Body = "data: {\"error\":{\"code\":429,\"message\":\"Rate limited\"}}\n\n"
        val server = FakeServer(listOf(Triple(200, sse429Body, null), Triple(200, okBody, null)))
        assertEquals(listOf("OK"), service(server).auto(consent = true))
        assertEquals(2, server.requests.size)
    }

    @Test
    fun connectionTest_retriesOnceWithTheDefaultModel() = runBlocking {
        val server = FakeServer(listOf(Triple(404, "{}", null), Triple(200, okBody, null)))
        val result = service(server, ModelCatalog.parse(catalogJson())!!)
            .testConnection(AIProvider.OPENAI, "missing-model", "k", AIProvider.OPENAI.defaultBaseURL)
        assertEquals("gpt-6-luna", result.model)
    }

    @Test
    fun rejectedTuning_isRetriedOnceWithoutIt() = runBlocking {
        val server = FakeServer(
            listOf(
                Triple(400, """{"error":{"message":"Unsupported parameter: reasoning_effort"}}""", null),
                Triple(200, okBody, null),
            )
        )
        val out = service(server).stream(
            AIProvider.OPENAI, "gpt-6-luna", "k", AIProvider.OPENAI.defaultBaseURL, "", hello, isFastTask = true,
        ).toList()
        assertEquals(listOf("OK"), out)
        assertFalse(JSONObject(server.requests.last().bodyText()).has("reasoning_effort"))
    }

    @Test
    fun malformedKey_isNeverQuotedInTheError() = runBlocking {
        try {
            service(FakeServer(emptyList())).stream(
                AIProvider.OPENAI, "gpt-6-luna", "sécret\u0001key", AIProvider.OPENAI.defaultBaseURL, "", hello,
            ).toList()
            fail("Expected AIServiceException")
        } catch (e: AIServiceException) {
            assertEquals(AIErrorKind.BAD_KEY, e.kind)
            assertFalse("cret" in e.message.orEmpty())
            assertNull(e.cause)
        }
    }

    // endregion
}
