package com.ritalai.app.system

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.util.Base64
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

data class EncodedImage(val base64: String, val mimeType: String)

data class OcrResult(
    val text: String,
    val lowConfidence: Boolean,
    val needsVisionFallback: Boolean,
)

object OcrService {
    suspend fun recognizeTextFromUri(context: Context, uri: Uri): String =
        recognizeTextDetailedFromUri(context, uri).text

    suspend fun recognizeTextDetailedFromUri(context: Context, uri: Uri): OcrResult = withContext(Dispatchers.IO) {
        val bitmap = decodeUpright(context, uri, 2048) ?: throw IOException("Unreadable image")
        val image = InputImage.fromBitmap(bitmap, 0)
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            val rawText = suspendCancellableCoroutine { cont ->
                recognizer.process(image)
                    .addOnSuccessListener { visionText ->
                        if (cont.isActive) cont.resume(visionText.text.trim())
                    }
                    .addOnFailureListener { e ->
                        if (cont.isActive) cont.resumeWithException(e)
                    }
                    .addOnCanceledListener {
                        if (cont.isActive) cont.cancel()
                    }
            }
            val lowConfidence = isLikelyLowConfidenceOrArabicFailure(rawText)
            OcrResult(
                text = rawText,
                lowConfidence = lowConfidence,
                needsVisionFallback = rawText.isBlank() || lowConfidence,
            )
        } finally {
            recognizer.close()
        }
    }

    /**
     * ML Kit's default recognizer is Latin-only; when pointed at Arabic/non-Latin images it either
     * returns empty text or fragmented symbols and 1-2 char gibberish tokens.
     */
    internal fun isLikelyLowConfidenceOrArabicFailure(text: String): Boolean {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return true
        val words = trimmed.split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return true
        val nonSpaceChars = trimmed.count { !it.isWhitespace() }.coerceAtLeast(1)
        val symbolChars = trimmed.count { !it.isLetterOrDigit() && !it.isWhitespace() }
        if (symbolChars.toFloat() / nonSpaceChars > 0.42f) return true
        val shortTokens = words.count { it.length <= 2 }
        return words.size >= 4 && shortTokens.toFloat() / words.size > 0.65f
    }

    private fun readExifMatrix(context: Context, uri: Uri): Matrix? {
        val orientation = runCatching {
            context.contentResolver.openInputStream(uri)?.use { stream ->
                ExifInterface(stream).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            }
        }.getOrNull() ?: return null

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> {
                matrix.setRotate(180f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.setRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.setRotate(-90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.setRotate(270f)
            else -> return null
        }
        return matrix
    }

    /** Decodes with EXIF rotation applied and the longest side at most [maxDimension]. */
    private fun decodeUpright(context: Context, uri: Uri, maxDimension: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (bounds.outWidth / sample > maxDimension * 2 || bounds.outHeight / sample > maxDimension * 2) {
            sample *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, decodeOpts)
        } ?: return null

        val exifMatrix = readExifMatrix(context, uri)
        val upright = if (exifMatrix != null) {
            Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, exifMatrix, true)
                .also { if (it !== decoded) decoded.recycle() }
        } else {
            decoded
        }

        val scale = minOf(1f, maxDimension.toFloat() / maxOf(upright.width, upright.height))
        return if (scale < 1f) {
            Bitmap.createScaledBitmap(
                upright,
                (upright.width * scale).toInt().coerceAtLeast(1),
                (upright.height * scale).toInt().coerceAtLeast(1),
                true,
            ).also { if (it !== upright) upright.recycle() }
        } else upright
    }

    suspend fun encodeUriToResizedBase64(
        context: Context,
        uri: Uri,
        maxDimension: Int = 1024,
        quality: Int = 82,
    ): EncodedImage? = withContext(Dispatchers.IO) {
        try {
            val scaled = decodeUpright(context, uri, maxDimension) ?: return@withContext null

            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
            scaled.recycle()
            // The bitmap is always re-encoded as JPEG, so report that real MIME type to providers.
            EncodedImage(Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP), "image/jpeg")
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }
}
