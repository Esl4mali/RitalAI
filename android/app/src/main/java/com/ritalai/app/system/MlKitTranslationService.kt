package com.ritalai.app.system

import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import com.ritalai.app.core.model.LanguageDetector
import com.ritalai.app.core.model.OfflineProblem
import com.ritalai.app.core.model.OfflineTranslationException
import com.ritalai.app.core.model.TranslationLanguage
import com.ritalai.app.core.service.FreeTranslationService
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

class MlKitTranslationService {
    private val modelManager = RemoteModelManager.getInstance()

    fun mlKitCode(lang: TranslationLanguage): String? {
        val tag = when (lang.isoCode.lowercase()) {
            "zh-cn", "zh-tw", "zh-hans", "zh-hant" -> "zh"
            else -> lang.isoCode
        }
        return TranslateLanguage.fromLanguageTag(tag)
    }

    fun isSupported(lang: TranslationLanguage): Boolean =
        lang == TranslationLanguage.AUTO || mlKitCode(lang) != null

    suspend fun getDownloadedLanguageCodes(): Set<String> = suspendCancellableCoroutine { cont ->
        modelManager.getDownloadedModels(TranslateRemoteModel::class.java)
            .addOnSuccessListener { models ->
                if (cont.isActive) cont.resume(models.map { it.language }.toSet())
            }
            .addOnFailureListener { e ->
                if (cont.isActive) cont.resumeWithException(e)
            }
            .addOnCanceledListener {
                if (cont.isActive) cont.cancel()
            }
    }

    suspend fun downloadModel(lang: TranslationLanguage): Unit = suspendCancellableCoroutine { cont ->
        val code = mlKitCode(lang)
            ?: return@suspendCancellableCoroutine cont.resumeWithException(
                OfflineTranslationException(OfflineProblem.UNSUPPORTED_LANGUAGE, lang.isoCode)
            )
        val model = TranslateRemoteModel.Builder(code).build()
        val conditions = DownloadConditions.Builder().build()
        modelManager.download(model, conditions)
            .addOnSuccessListener { if (cont.isActive) cont.resume(Unit) }
            .addOnFailureListener { e -> if (cont.isActive) cont.resumeWithException(e) }
            .addOnCanceledListener { if (cont.isActive) cont.cancel() }
    }

    suspend fun deleteModel(lang: TranslationLanguage): Unit = suspendCancellableCoroutine { cont ->
        val code = mlKitCode(lang)
            ?: return@suspendCancellableCoroutine cont.resume(Unit)
        val model = TranslateRemoteModel.Builder(code).build()
        modelManager.deleteDownloadedModel(model)
            .addOnSuccessListener { if (cont.isActive) cont.resume(Unit) }
            .addOnFailureListener { e -> if (cont.isActive) cont.resumeWithException(e) }
            .addOnCanceledListener { if (cont.isActive) cont.cancel() }
    }

    suspend fun translate(text: String, target: TranslationLanguage): String {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return ""

        val resolvedTarget = target.resolvedTarget(trimmed)
        var sourceCode = LanguageDetector.detectSourceISO(trimmed)
        if (sourceCode.lowercase().startsWith("zh")) sourceCode = "zh"
        val targetCode = mlKitCode(resolvedTarget)
            ?: throw OfflineTranslationException(OfflineProblem.UNSUPPORTED_LANGUAGE, resolvedTarget.isoCode)
        if (FreeTranslationService.sameLanguage(sourceCode, targetCode)) {
            return trimmed
        }
        val mlSource = TranslateLanguage.fromLanguageTag(sourceCode)
            ?: throw OfflineTranslationException(OfflineProblem.UNSUPPORTED_LANGUAGE, sourceCode)

        val missingModels = buildList {
            if (!isModelDownloaded(mlSource)) add(mlSource)
            if (!isModelDownloaded(targetCode)) add(targetCode)
        }
        if (missingModels.isNotEmpty()) {
            throw OfflineTranslationException(OfflineProblem.PACK_MISSING, missingModels.joinToString())
        }

        val options = TranslatorOptions.Builder()
            .setSourceLanguage(mlSource)
            .setTargetLanguage(targetCode)
            .build()
        val translator = Translation.getClient(options)

        try {
            return withTimeoutOrNull(30_000L) { translateWithClient(translator, trimmed) }
                ?: throw OfflineTranslationException(OfflineProblem.TIMEOUT)
        } finally {
            translator.close()
        }
    }

    private suspend fun isModelDownloaded(code: String): Boolean = suspendCancellableCoroutine { cont ->
        modelManager.isModelDownloaded(TranslateRemoteModel.Builder(code).build())
            .addOnSuccessListener { downloaded -> if (cont.isActive) cont.resume(downloaded) }
            .addOnFailureListener { e -> if (cont.isActive) cont.resumeWithException(e) }
            .addOnCanceledListener { if (cont.isActive) cont.cancel() }
    }

    private suspend fun translateWithClient(
        translator: com.google.mlkit.nl.translate.Translator,
        text: String,
    ): String = suspendCancellableCoroutine { cont ->
        translator.translate(text)
            .addOnSuccessListener { out -> if (cont.isActive) cont.resume(out.trim()) }
            .addOnFailureListener { e -> if (cont.isActive) cont.resumeWithException(e) }
            .addOnCanceledListener { if (cont.isActive) cont.cancel() }
    }
}
