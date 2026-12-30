package com.ritalai.app.core.localization

import com.ritalai.app.core.model.AIProvider
import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.MenuItem
import com.ritalai.app.core.model.OfflineProblem
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone
import com.ritalai.app.core.service.AIErrorKind

class L10n(val lang: AppLanguage) {
    private fun t(ar: String, en: String): String = if (lang == AppLanguage.ARABIC) ar else en
    /** A one-off label that needs no key of its own. */
    fun text(ar: String, en: String): String = t(ar, en)

    // Menu, bar and one-page settings
    fun menuItem(item: MenuItem): String = when (item) {
        MenuItem.TRANSLATE -> t("ترجمة", "Translate")
        MenuItem.IMPROVE -> t("تحسين", "Improve")
        MenuItem.UNDERSTAND -> t("شرح", "Understand")
        MenuItem.REPLY -> t("رد", "Reply")
        MenuItem.ASK -> t("اسأل", "Ask")
        MenuItem.SUMMARIZE -> t("تلخيص", "Summarize")
        MenuItem.FIX -> t("تصحيح", "Fix")
    }
    val bullets get() = t("نقاط", "Bullets")
    val translateTo get() = t("لغة الترجمة", "Translate to")
    val translationProvider get() = t("مقدم الخدمة", "Provider")
    val visual get() = t("بصري", "Visual")
    val settingsTitle get() = t("الإعدادات", "Settings")
    val searchShort get() = t("بحث", "Search")
    val tones get() = t("النبرة", "Tone")
    val fixShort get() = t("تصحيح", "Fix")
    val formal get() = t("رسمي", "Formal")
    val shorter get() = t("أقصر", "Shorter")
    val explainShort get() = t("شرح", "Explain")
    val summarizeShort get() = t("تلخيص", "Summary")
    val replyNeedsAi get() = t("يحتاج الرد الذكي إلى مزود ذكاء اصطناعي.", "Smart replies need an AI provider.")
    val switchToAuto get() = t("التبديل إلى التلقائي", "Switch to automatic")
    val askBarHint get() = t("اسأل أو اكتب ما تريد…", "Ask or type anything…")

    // Brand & Common
    val appName = "RitalAI"
    val close get() = t("إغلاق", "Close")
    val copy get() = t("نسخ", "Copy")
    val copied get() = t("تم النسخ", "Copied")
    val replaceInApp get() = t("استبدال", "Replace")
    val share get() = t("مشاركة", "Share")
    val readAloud get() = t("استماع", "Listen")
    val stopSpeaking get() = t("إيقاف الصوت", "Stop")
    val regenerate get() = t("إعادة", "Retry")
    val stop get() = t("إيقاف", "Stop")
    val send get() = t("إرسال", "Send")
    val clear get() = t("مسح", "Clear")
    val save get() = t("حفظ", "Save")
    val delete get() = t("حذف", "Delete")
    val add get() = t("إضافة", "Add")
    val edit get() = t("تعديل", "Edit")
    val cancel get() = t("إلغاء", "Cancel")
    val reset get() = t("استعادة الافتراضي", "Reset Defaults")
    val search get() = t("بحث...", "Search...")
    val apply get() = t("تطبيق", "Apply")
    val use get() = t("استخدام", "Use")
    val active get() = t("مفعّل", "Active")
    val more get() = t("المزيد", "More")
    val less get() = t("أقل", "Less")
    val back get() = t("رجوع", "Back")
    val expand get() = t("تكبير", "Expand")
    val collapse get() = t("تصغير", "Collapse")
    val openFullApp get() = t("القائمة الكاملة", "Full Panel")
    val openLink get() = t("فتح الرابط", "Open link")
    val moveUp get() = t("نقل لأعلى", "Move up")
    val moveDown get() = t("نقل لأسفل", "Move down")
    val pin get() = t("تثبيت", "Pin")
    val unpin get() = t("إلغاء التثبيت", "Unpin")
    val showKey get() = t("إظهار المفتاح", "Show key")
    val hideKey get() = t("إخفاء المفتاح", "Hide key")

    // Popup
    val convert get() = t("تحويل", "Convert")
    val ask get() = t("اسأل", "Ask")
    val askAboutText get() = t("اسأل عن هذا النص...", "Ask about this text...")
    val askQuestion get() = t("اكتب سؤالك...", "Write your question...")
    val emptyInputHint get() = t("اكتب نصاً أو الصقه أولاً.", "Type or paste some text first.")
    val changeEngine get() = t("محرك الترجمة", "Translation engine")
    val translateAfterDrop get() = t("الترجمة فور إفلات الفقاعة", "Translate immediately after a drop")
    val translateAfterDropHint get() = t(
        "عند إيقافه لا يُرسل أي نص قبل أن تختار إجراءً.",
        "When off, no text is sent until you choose an action."
    )
    val clearUseCounts get() = t("مسح ترتيب الاستخدام", "Clear usage order")
    val useCountsHint get() = t(
        "يقترب ما تستخدمه كثيراً من أول القائمة. نحفظ على جهازك عدد مرات الاستخدام فقط، دون أي نص.",
        "Tools you use often move closer to the front. Only the number of uses is kept on your device, never any text."
    )

    // Navigation
    val navQuick get() = t("الرئيسية", "Quick")
    val navHistory get() = t("السجل", "History")
    val navSettings get() = t("الإعدادات", "Settings")

    // Quick Panel
    val inputPlaceholder get() = t("اكتب أو الصق نصاً للترجمة...", "Type or paste text to translate or improve...")
    val askAIPlaceholder get() = t("اسأل الذكاء الاصطناعي أو اكتب أمراً مخصّصاً...", "Ask AI or write a custom instruction...")
    val followUpPlaceholder get() = t("اطلب تعديلاً أو متابعة على النتيجة...", "Refine or ask a follow-up...")
    val missingAPIKeyBanner get() = t("مفتاح API غير مضبوط لهذا المزوّد", "API key is not configured for this provider")
    val configureNow get() = t("ضبط الآن", "Configure")
    val paste get() = t("لصق", "Paste")
    val noHistoryYet get() = t("لا توجد عمليات سابقة بعد", "No recent items yet")
    val clearHistory get() = t("مسح السجل", "Clear History")
    val resultTitle get() = t("النتيجة", "Result")
    val thinking get() = t("جارٍ المعالجة...", "Working...")
    val dictionary get() = t("قاموس", "Dictionary")
    val wikipedia get() = t("ويكيبيديا", "Wikipedia")
    val webSearch get() = t("بحث ويب", "Web Search")
    val extensions get() = t("إضافات", "Extensions")
    val customPrompts get() = t("أوامر مخصّصة", "Custom Prompts")
    val pickLanguage get() = t("اختر اللغة", "Select Language")
    val searchLanguages get() = t("ابحث بالعربية أو الإنجليزية أو رمز اللغة...", "Search by name or ISO code...")
    val pinnedLanguages get() = t("اللغات المثبّتة", "Pinned Languages")
    val allLanguages get() = t("جميع اللغات", "All Languages")
    val noResults get() = t("لا توجد نتائج مطابقة", "No matching results")
    val sourceWord get() = t("النص الأصلي", "Original")
    val onDeviceNote get() = t(
        "محرّك ML Kit يعمل محلياً دون إنترنت بعد تنزيل حزمة اللغة.",
        "On-device ML Kit works offline after downloading the language pack."
    )
    val offlineModels get() = t("حزم الترجمة المحلية (ML Kit)", "Offline Packs (ML Kit)")
    val downloaded get() = t("مُنزّلة", "Downloaded")
    val download get() = t("تنزيل", "Download")
    val downloading get() = t("جارٍ التنزيل...", "Downloading...")
    val scanImageOcr get() = t("قراءة صورة OCR", "Scan Image OCR")
    val visionAnalyze get() = t("تحليل الصورة بالذكاء", "Analyze Image (AI)")
    val searchModels get() = t("بحث في الموديلات...", "Search models...")
    val imageWithoutText get() = t(
        "لم يُقرأ نص من الصورة. اضغط «تحليل الصورة بالذكاء» لقراءتها.",
        "No text was read from the image. Tap Analyze Image (AI) to read it."
    )
    val imageUnreadable get() = t("تعذّر فتح الصورة.", "Couldn't open the image.")
    val noDefinition get() = t("لم يُعثر على تعريف", "No definition found")
    val noArticle get() = t("لا توجد مقالة مطابقة في ويكيبيديا", "No matching Wikipedia article")
    val offlineTranslationNote get() = t("ترجمة محلية دون إنترنت", "Offline translation")
    val invalidServerUrl get() = t("رابط خادم الترجمة غير صحيح.", "The translation server address isn't valid.")
    val noModelsReturned get() = t("لم يُرجع المزوّد أي موديلات", "The provider returned no models")
    fun modelsCount(count: Int): String = t("عدد الموديلات: $count", "Models: $count")
    fun offlineError(problem: OfflineProblem, detail: String): String = when (problem) {
        OfflineProblem.UNSUPPORTED_LANGUAGE -> t("الترجمة المحلية لا تدعم هذه اللغة ($detail).", "Offline translation doesn't support this language ($detail).")
        OfflineProblem.PACK_MISSING -> t("حزمة اللغة غير منزّلة ($detail). نزّلها من الإعدادات.", "The language pack isn't downloaded ($detail). Get it in settings.")
        OfflineProblem.TIMEOUT -> t("استغرقت الترجمة المحلية وقتاً طويلاً. أعد المحاولة.", "Offline translation took too long. Try again.")
    }
    val editService get() = t("تخصيص الخدمة", "Customize Service")

    // Settings Tabs
    val settingsProviders get() = t("المزوّدات", "Providers")
    val settingsEngines get() = t("المحركات واللغات", "Engines")
    val settingsServices get() = t("الخدمات", "Services")
    val settingsAppearance get() = t("المظهر", "Appearance")
    val settingsSystem get() = t("النظام", "System")

    // Provider Settings
    val provider get() = t("مزوّد الذكاء الاصطناعي", "AI Provider")
    val apiKey get() = t("مفتاح API", "API Key")
    val getApiKey get() = t("احصل على المفتاح", "Get API Key")
    val baseURL get() = t("رابط الخادم (Base URL)", "Base URL")
    val model get() = t("الموديل", "Model")
    val autoFreeModel get() = t("الموديل الموصى به", "Recommended model")
    val fetchModels get() = t("تحديث قائمة الموديلات", "Fetch Live Models")
    val fetchingModels get() = t("جارٍ الجلب...", "Fetching...")
    val modelsFetched get() = t("تم تحديث الموديلات", "Models updated")
    val savedModels get() = t("الموديلات المحفوظة", "Saved Model Profiles")
    val saveCurrentModel get() = t("حفظ الموديل الحالي", "Save Current Profile")
    val saveModel get() = t("حفظ الموديل", "Save Model")
    val testConnection get() = t("اختبار الاتصال", "Test Connection")
    val testingConnection get() = t("جارٍ الاختبار...", "Testing...")
    val autoBestFreeHint get() = t("اتركه فارغاً لاستخدام الموديل الموصى به", "Leave blank for the recommended model")
    val autoBestFreeBadge get() = t("الموصى به", "Recommended")
    val freeBadge get() = t("مجاني", "FREE")
    val editModel get() = t("تعديل الموديل", "Edit Model")
    val profileName get() = t("اسم الموديل المحفوظ", "Profile Name")
    val modelSaved get() = t("تم حفظ الموديل في قائمتك", "Model saved to your profiles")
    val encryptedHint get() = t("يُحفظ المفتاح مشفّراً داخل Android Keystore", "Stored encrypted in Android Keystore")

    // Automatic (free), sign-in and pasted keys
    val autoProvider get() = t("تلقائي (مجاني)", "Automatic (free)")
    val autoProviderHint get() = t(
        "ذكاء اصطناعي بلا حساب ولا مفتاح، وله حد استخدام. للنصوص فقط.",
        "AI with no account and no key, within a usage limit. Text only."
    )
    val freeSourceConsent get() = t(
        "المصدر المجاني (Kilo) قد يمرّر نصك إلى مزوّدين يحتفظون به ويستخدمونه لتحسين خدماتهم، فلا ترسل عبره نصوصاً خاصة.",
        "The free source (Kilo) may pass your text to providers that keep it and use it to improve their services, so don't send private text through it."
    )
    val useFreeSource get() = t("استخدام المصدر المجاني", "Use the free source")
    val allowFreeSource get() = t("السماح بالمصدر المجاني", "Allow the free source")
    val signInOpenRouter get() = t("الدخول عبر OpenRouter", "Sign in with OpenRouter")
    val signInOpenRouterHint get() = t(
        "سجّل الدخول بحسابك لاستخدام موديلات OpenRouter المجانية بلا نسخ مفاتيح.",
        "Use your account to get OpenRouter's free models without copying keys."
    )
    val signInSteps get() = t(
        "وافق في المتصفح، ثم انسخ الرمز الظاهر والصقه هنا خلال 10 دقائق.",
        "Approve in the browser, then copy the code it shows and paste it here within 10 minutes."
    )
    val signInCode get() = t("رمز الدخول", "Sign-in code")
    val confirm get() = t("تأكيد", "Confirm")
    val startOver get() = t("البدء من جديد", "Start over")
    val signedIn get() = t("تم الدخول ✓", "Signed in ✓")
    val signOut get() = t("تسجيل الخروج", "Sign out")
    val inUse get() = t("قيد الاستخدام ✓", "In use ✓")
    val pasteKeyTitle get() = t("لصق مفتاح", "Paste a key")
    val pasteKeyHint get() = t(
        "الصق أي مفتاح API وسيتعرّف التطبيق على المزوّد ويختبره تلقائياً.",
        "Paste any API key. The app recognizes the provider and tests it."
    )
    val chooseKeyProvider get() = t("لم نتعرّف على المفتاح. لأي مزوّد هو؟", "Key not recognized. Which provider is it for?")
    val advanced get() = t("خيارات متقدمة", "Advanced")
    val freeLlmPreset get() = t("ضبط FreeLLMAPI المحلي", "Set up local FreeLLMAPI")
    val showDetails get() = t("عرض التفاصيل", "Show details")
    val hideDetails get() = t("إخفاء التفاصيل", "Hide details")
    fun testSucceeded(model: String, elapsedMs: Long): String =
        t("يعمل ✓ $model خلال $elapsedMs مللي ثانية", "Working ✓ $model in $elapsedMs ms")
    fun testUsedDefault(unavailable: String): String =
        t("الموديل $unavailable غير متاح، فاستُخدم الموصى به.", "$unavailable isn't available, so the recommended model was used.")

    fun providerTitle(provider: AIProvider): String =
        if (provider == AIProvider.AUTO) autoProvider else provider.displayName

    fun aiError(kind: AIErrorKind): String = when (kind) {
        AIErrorKind.MISSING_KEY -> t("لا يوجد مفتاح لهذا المزوّد. أضفه من الإعدادات.", "There's no key for this provider. Add one in settings.")
        AIErrorKind.BAD_KEY -> t("المفتاح غير صحيح أو لا يملك الصلاحية.", "The key is wrong or doesn't have access.")
        AIErrorKind.RATE_LIMIT -> t("وصلت إلى حد الاستخدام. انتظر قليلاً ثم أعد المحاولة.", "You've reached the usage limit. Wait a little, then try again.")
        AIErrorKind.NO_CREDIT -> t("لا يوجد رصيد كافٍ في حسابك لدى المزوّد.", "Your account with this provider is out of credit.")
        AIErrorKind.MODEL_UNAVAILABLE -> t("هذا الموديل غير متاح. اختر موديلاً آخر.", "This model isn't available. Choose another one.")
        AIErrorKind.TIMEOUT -> t("لم يصل رد في الوقت المحدد. أعد المحاولة.", "No answer in time. Try again.")
        AIErrorKind.OFFLINE -> t("تعذّر الاتصال. تحقق من الإنترنت.", "Couldn't connect. Check your internet connection.")
        AIErrorKind.SERVER -> t("المزوّد يواجه عطلاً مؤقتاً. أعد المحاولة بعد قليل.", "The provider is having a problem. Try again shortly.")
        AIErrorKind.FREE_EXHAUSTED -> t("انتهى الحد المجاني حالياً. انتظر قليلاً أو سجّل الدخول عبر OpenRouter.", "Free limit reached. Wait a little or sign in with OpenRouter.")
        AIErrorKind.FREE_UNAVAILABLE -> t("المصدر المجاني غير متاح حالياً. سجّل الدخول عبر OpenRouter أو أضف مفتاحاً.", "The free source isn't available right now. Sign in with OpenRouter or add a key.")
        AIErrorKind.CONSENT_REQUIRED -> t("وافق على استخدام المصدر المجاني أولاً.", "Allow the free source first.")
        AIErrorKind.IMAGE_UNSUPPORTED -> t("المصدر المجاني للنصوص فقط. للصور سجّل الدخول عبر OpenRouter أو أضف مفتاحاً.", "The free source is text only. For images, sign in with OpenRouter or add a key.")
        AIErrorKind.UNKNOWN -> t("تعذّر إكمال الطلب.", "The request couldn't be completed.")
    }

    fun signInError(kind: AIErrorKind): String =
        if (kind == AIErrorKind.BAD_KEY) t("الرمز غير صحيح أو انتهت صلاحيته. ابدأ من جديد.", "The code is wrong or has expired. Start over.")
        else aiError(kind)

    // Engine Settings
    val defaultEngine get() = t("محرّك الترجمة الافتراضي", "Default Translation Engine")
    val enabledEngines get() = t("المحركات المفعّلة", "Enabled Engines")
    val defaultTargetLang get() = t("لغة الترجمة الافتراضية", "Default Target Language")
    val libreURL get() = t("رابط LibreTranslate", "LibreTranslate Server URL")

    // Services Settings
    val customizeServices get() = t("ترتيب وتخصيص الخدمات", "Reorder & Customize Services")
    val serviceTitle get() = t("الاسم المخصّص", "Custom Title")
    val servicePrompt get() = t("تعليمات الذكاء الاصطناعي (اختياري)", "Custom AI Instruction (optional)")
    val addCustomPrompt get() = t("إضافة أمر مخصّص", "Add Custom Prompt")
    val promptTitle get() = t("عنوان الأمر", "Prompt Title")
    val promptInstruction get() = t("التعليمات", "Instruction")

    // Appearance Settings
    val uiLanguage get() = t("لغة الواجهة", "UI Language")
    val appearanceMode get() = t("وضع المظهر", "Appearance Mode")
    val accentTheme get() = t("لون التمييز", "Accent Theme")
    val glassStyle get() = t("نمط الزجاج", "Glass Style")
    val customColor get() = t("لون مخصّص", "Custom Color")
    val livePreview get() = t("معاينة مباشرة", "Live Preview")
    val dynamicColorTitle get() = t("ألوان النظام الديناميكية", "Dynamic Color")
    val dynamicColorSubtitle get() = t("مزامنة ألوان التطبيق مع خلفية الجهاز (Material You)", "Match app accents to your wallpaper (Material You)")
    val downloadPackNow get() = t("تنزيل الحزمة الآن", "Download pack now")
    val undo get() = t("تراجع", "Undo")
    val deletedItem get() = t("تم الحذف", "Deleted")
    val copiedToast get() = t("تم النسخ إلى الحافظة", "Copied to clipboard")
    val swapLanguages get() = t("تبديل اللغتين", "Swap languages")
    val writingToolsGroup get() = t("الكتابة", "Writing")
    val referenceToolsGroup get() = t("المرجع", "Reference")
    val extensionsToolsGroup get() = t("الإضافات", "Extensions")

    // System & Updates
    val systemIntegration get() = t("دمج النظام", "System Integration")
    val processTextInfo get() = t(
        "حدد أي نص في أي تطبيق ثم اضغط «RitalAI» من قائمة النص العائمة للترجمة أو الاستبدال الفوري.",
        "Select text in any app and tap 'RitalAI' in the text toolbar to translate or replace instantly."
    )
    val quickTileInfo get() = t(
        "اسحب شريط الإشعارات وأضف مربّع «RitalAI» للوصول الفوري من أي شاشة.",
        "Add the 'RitalAI' Quick Settings tile for instant access from any screen."
    )
    val overlayPermission get() = t("صلاحية الفقاعة العائمة", "Floating Bubble Permission")
    val grantPermission get() = t("منح الصلاحية", "Grant Permission")
    val granted get() = t("ممنوحة", "Granted")
    val bubbleTitle get() = t("الفقاعة العائمة (Edge-Peek)", "Floating Edge-Peek Bubble")
    val showBubble get() = t("إظهار الفقاعة العائمة", "Show Floating Bubble")
    val bubbleEdge get() = t("حافة الشاشة", "Screen Edge")
    val edgeLeft get() = t("يسار", "Left")
    val edgeRight get() = t("يمين", "Right")
    val bubblePosition get() = t("الارتفاع على الحافة", "Vertical Position")
    val startOnBoot get() = t("تشغيل تلقائي بعد إعادة التشغيل", "Start on Boot")
    val dragToSelectLabel get() = t("سحب الفقاعة لالتقاط الفقرة تلقائياً", "Drag bubble to auto-select paragraph")
    val dragToSelectHint get() = t(
        "اسحب الفقاعة فوق أي فقرة لتحديدها، ثم اختر ما تريد (يتطلب إمكانية الوصول).",
        "Drag the bubble over any paragraph to capture it, then choose an action (requires Accessibility)."
    )
    val accessibilityDragBanner get() = t(
        "لتحديد الفقرة تلقائياً عند السحب والإفلات، فعّل خدمة إمكانية الوصول لـ RitalAI.",
        "Enable RitalAI Accessibility Service to auto-select paragraphs on drag & drop."
    )
    val enableNow get() = t("تفعيل", "Enable")
    val noTextFoundHint get() = t(
        "لم يُعثر على نص قابل للقراءة تحت الفقاعة — الصق النص أو استخدم OCR.",
        "No readable text detected under the bubble — paste text or use OCR."
    )
    val accessibilityTitle get() = t("خدمة إمكانية الوصول (اختياري)", "Accessibility Service (Optional)")
    val accessibilityHint get() = t(
        "لقراءة واستبدال النص داخل التطبيقات التي لا تدعم قائمة النص العائمة.",
        "Helps read/replace text in apps that don't support ACTION_PROCESS_TEXT."
    )
    val openSettings get() = t("فتح الإعدادات", "Open Settings")
    val enabledLabel get() = t("مفعّلة", "Enabled")
    val disabledLabel get() = t("غير مفعّلة", "Disabled")
    val glossariesTitle get() = t("القواميس المخصّصة", "Custom Glossaries")
    val importGlossary get() = t("استيراد CSV/TSV/JSON", "Import CSV/TSV/JSON")
    val exportGlossary get() = t("تصدير CSV", "Export CSV")
    val termLabel get() = t("المصطلح", "Term")
    val definitionLabel get() = t("التعريف", "Definition")
    val extensionsTitle get() = t("الإضافات الخارجية (.auraext)", "External Extensions (.auraext)")
    val importExtension get() = t("استيراد إضافة", "Import Extension")
    val extName get() = t("اسم الإضافة", "Extension Name")
    val extEndpoint get() = t("رابط القالب ({text})", "URL Template ({text})")
    val downloadAndInstall get() = t("تنزيل وتثبيت APK", "Download & Install APK")
    val installPermissionNote get() = t("اسمح بتثبيت التطبيقات من هذا المصدر لإكمال التحديث.", "Allow installing unknown apps from RitalAI to complete the update.")
    val bubblePhase2Note get() = t(
        "اسحب الفقاعة لحافة الشاشة لتحريكها، أو أسقطها فوق أي فقرة لالتقاطها، أو اضغط لفتح النافذة السريعة.",
        "Drag to a screen edge to reposition, drop over any paragraph to capture it, or tap to open the popup."
    )
    val updatesTitle get() = t("التحديثات", "Updates")
    val autoCheckUpdates get() = t("فحص تلقائي للتحديثات", "Auto-check for updates")
    val checkNow get() = t("فحص التحديثات الآن", "Check Now")
    val checking get() = t("جارٍ الفحص...", "Checking...")
    val upToDate get() = t("لديك أحدث إصدار", "You're up to date")
    val updateAvailable get() = t("يتوفر إصدار جديد", "Update available")
    val updateNow get() = t("حدّث الآن", "Update now")
    val notNow get() = t("ليس الآن", "Not now")
    val installNow get() = t("تثبيت التحديث", "Install update")
    val updateReady get() = t("تم تنزيل التحديث والتحقق منه.", "The update is downloaded and verified.")
    val updateDownloadFailed get() = t("فشل تنزيل التحديث. أعد المحاولة.", "The update download failed. Try again.")
    val updateRejected get() = t("لم يجتز ملف التحديث التحقق، فتم حذفه. نزّله من صفحة الإصدار.", "The update file didn't pass verification and was deleted. Download it from the release page.")
    val openRelease get() = t("فتح التحميل", "Download Release")
    val versionLabel get() = t("الإصدار الحالي", "Current Version")
    val batteryFriendlyNote get() = t(
        "تطبيق أصلي خفيف يعمل عند الطلب بدون خدمات خلفية تستهلك البطارية.",
        "Lightweight native app running on-demand with zero background battery drain."
    )

    // Actions (short grid labels)
    fun actionTitle(action: WritingAction): String = when (action) {
        WritingAction.TRANSLATE -> t("ترجمة", "Translate")
        WritingAction.FIX_GRAMMAR -> t("تصحيح", "Fix")
        WritingAction.REWRITE -> t("إعادة صياغة", "Rewrite")
        WritingAction.TONE -> t("النبرة", "Tone")
        WritingAction.SUMMARIZE -> t("تلخيص", "Summary")
        WritingAction.SMART_REPLY -> t("رد ذكي", "Reply")
        WritingAction.EXPLAIN -> t("شرح", "Explain")
        WritingAction.EXPAND -> t("توسيع", "Expand")
        WritingAction.PARAPHRASE -> t("صياغة بديلة", "Paraphrase")
        WritingAction.ASK_AI -> t("اسأل AI", "Ask AI")
        WritingAction.VISION_SEARCH -> t("تحليل صورة", "Vision")
    }

    fun toneTitle(tone: WritingTone): String = when (tone) {
        WritingTone.FORMAL -> t("رسمي", "Formal")
        WritingTone.PROFESSIONAL -> t("احترافي", "Professional")
        WritingTone.FRIENDLY -> t("ودّي", "Friendly")
        WritingTone.CASUAL -> t("عفوي", "Casual")
        WritingTone.ENGAGING -> t("جذّاب", "Engaging")
        WritingTone.CONFIDENT -> t("واثق", "Confident")
        WritingTone.CONCISE -> t("موجز", "Concise")
        WritingTone.HUMOROUS -> t("فكاهي", "Humorous")
        WritingTone.COMPASSIONATE -> t("متعاطف", "Compassionate")
        WritingTone.ROMANTIC -> t("رومانسي", "Romantic")
        WritingTone.SARCASTIC -> t("ساخر", "Sarcastic")
    }

    fun engineTitle(engine: TranslationEngine): String = when (engine) {
        TranslationEngine.GOOGLE_DIRECT -> t("Google", "Google")
        TranslationEngine.MLKIT_ON_DEVICE -> t("محلي", "On-Device")
        TranslationEngine.MY_MEMORY -> t("MyMemory", "MyMemory")
        TranslationEngine.LIBRE_TRANSLATE -> t("Libre", "Libre")
        TranslationEngine.AI_MODEL -> t("ذكاء AI", "AI Model")
    }

    fun appearanceTitle(mode: AppearanceMode): String = when (mode) {
        AppearanceMode.SYSTEM -> t("النظام", "System")
        AppearanceMode.DARK -> t("داكن OLED", "Dark OLED")
        AppearanceMode.LIGHT -> t("فاتح", "Light")
    }

    fun accentTitle(theme: AccentTheme): String = when (theme) {
        AccentTheme.AURA -> t("ريتال سماوي", "Rital Cyan")
        AccentTheme.OCEAN -> t("المحيط", "Ocean")
        AccentTheme.EMERALD -> t("الزمرد", "Emerald")
        AccentTheme.SUNSET -> t("الغروب", "Sunset")
        AccentTheme.ROYAL -> t("الملكي", "Royal")
        AccentTheme.GRAPHITE -> t("جرافيت", "Graphite")
        AccentTheme.PURE_WHITE -> t("أبيض نقي", "Pure White")
        AccentTheme.PURE_BLACK -> t("أسود فاحم", "Pure Black")
        AccentTheme.CUSTOM -> t("مخصّص", "Custom")
    }

    fun glassTitle(style: GlassStyle): String = when (style) {
        GlassStyle.LIQUID_GLASS -> t("زجاج سائل", "Liquid Glass")
        GlassStyle.GLASS -> t("زجاجي", "Glass")
        GlassStyle.TRANSLUCENT -> t("شبه شفاف", "Translucent")
        GlassStyle.SOLID -> t("صلب OLED", "Solid OLED")
    }
}
