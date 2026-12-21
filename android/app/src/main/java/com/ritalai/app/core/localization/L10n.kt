package com.ritalai.app.core.localization

import com.ritalai.app.core.model.AccentTheme
import com.ritalai.app.core.model.AppLanguage
import com.ritalai.app.core.model.AppearanceMode
import com.ritalai.app.core.model.GlassStyle
import com.ritalai.app.core.model.TranslationEngine
import com.ritalai.app.core.model.WritingAction
import com.ritalai.app.core.model.WritingTone

class L10n(val lang: AppLanguage) {
    private fun t(ar: String, en: String): String = if (lang == AppLanguage.ARABIC) ar else en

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

    // Navigation
    val navQuick get() = t("الرئيسية", "Quick")
    val navHistory get() = t("السجل", "History")
    val navSettings get() = t("الإعدادات", "Settings")

    // Quick Panel
    val inputPlaceholder get() = t("اكتب أو الصق نصاً للترجمة أو التحسين...", "Type or paste text to translate or improve...")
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
    val pickTone get() = t("اختر النبرة", "Pick a Tone")
    val pickLanguage get() = t("اختر اللغة", "Select Language")
    val searchLanguages get() = t("ابحث بالعربية أو الإنجليزية أو رمز اللغة...", "Search by name or ISO code...")
    val pinnedLanguages get() = t("اللغات المثبّتة", "Pinned Languages")
    val allLanguages get() = t("جميع اللغات", "All Languages")
    val noResults get() = t("لا توجد نتائج مطابقة", "No matching results")
    val sourceWord get() = t("النص الأصلي", "Original")
    val onDeviceNote get() = t(
        "محرّك ML Kit المحلي سيتوفر في المرحلة الثانية — يتم التحويل مؤقتاً عبر Google المباشر.",
        "On-device ML Kit engine arrives in Phase 2 — using Google Direct temporarily."
    )

    // ProcessText Sheet
    val processTextHint get() = t("اضغط استبدال لتغيير النص داخل التطبيق مباشرةً", "Tap Replace to update text directly in-app")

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
    val autoFreeModel get() = t("اختيار تلقائي لأفضل موديل مجاني", "Auto-pick best free model")
    val fetchModels get() = t("تحديث قائمة الموديلات", "Fetch Live Models")
    val fetchingModels get() = t("جارٍ الجلب...", "Fetching...")
    val modelsFetched get() = t("تم تحديث الموديلات", "Models updated")
    val savedModels get() = t("الموديلات المحفوظة", "Saved Model Profiles")
    val saveCurrentModel get() = t("حفظ الموديل الحالي", "Save Current Profile")
    val profileName get() = t("اسم الموديل المحفوظ", "Profile Name")
    val encryptedHint get() = t("يُحفظ المفتاح مشفّراً داخل Android Keystore", "Stored encrypted in Android Keystore")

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
    val bubblePhase2Note get() = t(
        "خدمة الفقاعة العائمة على حافة الشاشة والتقاط الشاشة OCR قادمة في المرحلة الثانية.",
        "Edge-peek floating bubble service and screen OCR are coming in Phase 2."
    )
    val updatesTitle get() = t("التحديثات", "Updates")
    val autoCheckUpdates get() = t("فحص تلقائي للتحديثات", "Auto-check for updates")
    val checkNow get() = t("فحص التحديثات الآن", "Check Now")
    val checking get() = t("جارٍ الفحص...", "Checking...")
    val upToDate get() = t("لديك أحدث إصدار", "You're up to date")
    val updateAvailable get() = t("يتوفر إصدار جديد", "Update available")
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
