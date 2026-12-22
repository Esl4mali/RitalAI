package com.ritalai.app.core.service

import org.json.JSONArray
import org.json.JSONObject

/**
 * AOSP's built-in `org.json` returns the literal string `"null"` from `optString()`
 * when a key's value is JSON `null` (whereas Maven's `org.json` in unit tests returns `""`).
 * Always use these helpers when reading optional string fields.
 */
fun JSONObject.optStringOrEmpty(key: String, fallback: String = ""): String =
    if (isNull(key)) fallback else optString(key, fallback)

fun JSONArray.optStringOrEmpty(index: Int, fallback: String = ""): String =
    if (isNull(index)) fallback else optString(index, fallback)
