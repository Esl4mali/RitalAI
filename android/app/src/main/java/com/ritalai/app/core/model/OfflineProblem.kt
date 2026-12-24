package com.ritalai.app.core.model

enum class OfflineProblem { UNSUPPORTED_LANGUAGE, PACK_MISSING, TIMEOUT }

/** [detail] holds language codes only; the wording lives in L10n. */
class OfflineTranslationException(val problem: OfflineProblem, val detail: String = "") :
    Exception("$problem $detail".trim())
