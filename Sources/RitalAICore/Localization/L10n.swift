import Foundation
import NaturalLanguage

public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case arabic = "ar"
    case english = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .arabic: return "العربية"
        case .english: return "English"
        }
    }
}

public enum TextDirection: Equatable, Sendable {
    case rtl
    case ltr
}

public enum LanguageDetector {
    /// Returns true if the text contains at least as many Arabic characters as Latin letters.
    public static func containsMostlyArabic(_ text: String) -> Bool {
        var arabicCount = 0
        var latinCount = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v) {
                arabicCount += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                latinCount += 1
            }
        }
        return arabicCount > 0 && arabicCount >= latinCount
    }

    /// Determines writing direction (.rtl for Arabic, .ltr for English/Latin) for a text snippet,
    /// falling back to the app UI language when the text has no letters.
    public static func writingDirection(for text: String, fallback: AppLanguage) -> TextDirection {
        var rtlCount = 0
        var ltrCount = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v) {
                rtlCount += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                ltrCount += 1
            }
        }
        if rtlCount == 0 && ltrCount == 0 {
            return fallback == .arabic ? .rtl : .ltr
        }
        return rtlCount >= ltrCount ? .rtl : .ltr
    }

    /// Detects the dominant ISO-639 language code for free translation engines.
    public static func detectSourceISO(for text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let lang = recognizer.dominantLanguage, lang != .undetermined {
            let code = lang.rawValue
            if code.hasPrefix("zh") { return "zh-CN" }
            if let base = code.split(separator: "-").first {
                return String(base)
            }
            return code
        }
        return containsMostlyArabic(text) ? "ar" : "en"
    }
}

public struct L10n {
    public let lang: AppLanguage

    public init(_ lang: AppLanguage) {
        self.lang = lang
    }

    private func t(_ ar: String, _ en: String) -> String {
        lang == .arabic ? ar : en
    }

    // MARK: - Brand & Common
    public var appName: String { "RitalAI" }
    /// A one-off label that needs no key of its own.
    public func text(_ ar: String, _ en: String) -> String { t(ar, en) }

    // MARK: - Menu and bar
    public func menuItem(_ item: MenuItem) -> String {
        switch item {
        case .translate: return t("ترجمة", "Translate")
        case .improve: return t("تحسين", "Improve")
        case .understand: return t("شرح", "Understand")
        case .reply: return t("رد", "Reply")
        case .ask: return t("اسأل", "Ask")
        case .summarize: return t("تلخيص", "Summarize")
        case .fix: return t("تصحيح", "Fix")
        }
    }
    public var bullets: String { t("نقاط", "Bullets") }
    public var translateTo: String { t("لغة الترجمة", "Translate to") }
    public var translationProvider: String { t("مقدم الخدمة", "Provider") }
    public var visual: String { t("بصري", "Visual") }
    public var searchShort: String { t("بحث", "Search") }
    public var tones: String { t("النبرة", "Tone") }
    public var fixShort: String { t("تصحيح", "Fix") }
    public var formal: String { t("رسمي", "Formal") }
    public var shorter: String { t("أقصر", "Shorter") }
    public var explainShort: String { t("شرح", "Explain") }
    public var summarizeShort: String { t("تلخيص", "Summary") }
    public var replyNeedsAi: String { t("يحتاج الرد الذكي إلى مزود ذكاء اصطناعي.", "Smart replies need an AI provider.") }
    public var switchToAuto: String { t("التبديل إلى التلقائي", "Switch to automatic") }
    public var askBarHint: String { t("اسأل أو اكتب ما تريد…", "Ask or type anything…") }

    public var close: String { t("إغلاق", "Close") }
    public var copy: String { t("نسخ", "Copy") }
    public var copied: String { t("تم النسخ", "Copied") }
    public var replaceInApp: String { t("استبدال", "Replace") }
    public var regenerate: String { t("إعادة التوليد", "Regenerate") }
    public var stop: String { t("إيقاف", "Stop") }
    public var send: String { t("إرسال", "Send") }
    public var clear: String { t("مسح", "Clear") }
    public var save: String { t("حفظ", "Save") }
    public var delete: String { t("حذف", "Delete") }
    public var add: String { t("إضافة", "Add") }
    public var cancel: String { t("إلغاء", "Cancel") }
    public var pinPanel: String { t("تثبيت اللوحة", "Pin Panel") }
    public var unpinPanel: String { t("إلغاء التثبيت", "Unpin Panel") }
    public var history: String { t("السجل", "History") }
    public var settings: String { t("الإعدادات", "Settings") }
    public var quit: String { t("إنهاء RitalAI", "Quit RitalAI") }

    // MARK: - Quick Panel
    public var selectedTextPlaceholder: String { t("أدخل نصاً أو حدّد نصاً في أي تطبيق...", "Type or select text in any app...") }
    public var askAIPlaceholder: String { t("اسأل الذكاء الاصطناعي أو اكتب أمراً مخصّصاً...", "Ask AI or write a custom instruction...") }
    public var followUpPlaceholder: String { t("أضف متابعة أو تعديلاً على النتيجة...", "Ask a follow-up or refine...") }
    public var missingAPIKeyBanner: String { t("مفتاح API غير مضبوط لهذا المزوّد", "API key is not configured for this provider") }
    public var configureNow: String { t("ضبط المفتاح", "Configure Key") }
    public var copyOCRText: String { t("نسخ النص المستخرج", "Copy OCR Text") }
    public var noHistoryYet: String { t("لا توجد عمليات سابقة بعد", "No recent items yet") }
    public var clearHistory: String { t("مسح السجل", "Clear History") }
    public var replaceRefusedCopied: String {
        t("تعذّر الاستبدال في هذا التطبيق. نُسخ النص، الصقه بـ ⌘V.", "Couldn't replace in this app. Text copied, paste it with ⌘V.")
    }

    public var appleTranslateTimedOut: String {
        t("استغرقت ترجمة Apple وقتاً طويلاً. حاول مرة أخرى أو بنص أقصر.", "Apple translation took too long. Try again or use shorter text.")
    }

    public var accessibilityNeededForReplace: String {
        t("فعّل صلاحية إمكانية الوصول لاستبدال النص تلقائياً (تم نسخ النتيجة للحافظة)", "Enable Accessibility permission for auto-replace (result copied to clipboard)")
    }
    public var screenOverlayInstruction: String {
        t("ارسم دائرة أو مربعاً حول أي جزء من الشاشة لتحليله  •  Esc للإلغاء", "Draw a circle or box around any screen area to analyze  •  Esc to cancel")
    }

    // MARK: - Actions
    public func title(for action: WritingAction) -> String {
        switch action {
        case .fixGrammar: return t("تصحيح", "Grammar")
        case .rewrite: return t("إعادة صياغة", "Rewrite")
        case .tone: return t("النبرة", "Tone")
        case .smartReply: return t("رد", "Reply")
        case .summarize: return t("تلخيص", "Summarize")
        case .explain: return t("شرح", "Explain")
        case .expand: return t("توسيع", "Expand")
        case .paraphrase: return t("صياغة", "Paraphrase")
        case .translate: return t("ترجمة", "Translate")
        case .askAI: return t("اسأل", "Ask")
        case .visionSearch: return t("بصري", "Lens")
        }
    }

    public func title(for tone: WritingTone) -> String {
        switch tone {
        case .formal: return t("رسمي", "Formal")
        case .professional: return t("احترافي", "Professional")
        case .friendly: return t("ودود", "Friendly")
        case .casual: return t("عفوي", "Casual")
        case .engaging: return t("جذاب", "Engaging")
        case .confident: return t("واثق", "Confident")
        case .concise: return t("موجز", "Concise")
        case .humorous: return t("فكاهي", "Humorous")
        case .compassionate: return t("متعاطف", "Compassionate")
        case .romantic: return t("رومانسي", "Romantic")
        case .sarcastic: return t("ساخر", "Sarcastic")
        }
    }

    public func title(for language: TranslationLanguage) -> String {
        if language == .auto {
            return t("تلقائي (عربي ↔ إنجليزي)", "Auto (AR ↔ EN)")
        }
        return t(language.arabicName, language.englishName)
    }

    public func shortLanguageTitle(for language: TranslationLanguage) -> String {
        if language == .auto {
            return t("تلقائي", "Auto")
        }
        return t(language.arabicName, language.englishName)
    }

    // MARK: - Menu Bar & Bubble
    public var openQuickPanel: String { t("فتح اللوحة السريعة", "Open Quick Panel") }
    public var openApp: String { t("فتح البرنامج", "Open RitalAI") }
    public var mainMenu: String { t("القائمة الرئيسية", "Main Menu") }
    public var circleToSearch: String { t("تحديد من الشاشة (Circle to Search)", "Circle to Search") }
    public var showFloatingBubble: String { t("إظهار الأيقونة العائمة", "Show Floating Bubble") }
    public var hideFloatingBubble: String { t("إخفاء الأيقونة العائمة", "Hide Floating Bubble") }

    // MARK: - Settings Tabs
    public var tabAPI: String { t("المزوّد والمفتاح", "API & Provider") }
    public var tabShortcuts: String { t("الاختصارات والفقاعة", "Shortcuts & Bubble") }
    public var tabCustomPrompts: String { t("أوامر مخصّصة", "Custom Prompts") }
    public var tabPermissions: String { t("الصلاحيات واللغة", "Permissions & Language") }

    // MARK: - API Settings
    public var providerLabel: String { t("مزوّد الذكاء الاصطناعي", "AI Provider") }
    public var modelLabel: String { t("النموذج (Model)", "Model") }
    public var apiKeyLabel: String { t("مفتاح API", "API Key") }
    public var apiKeyPlaceholder: String { t("ألصق مفتاح API الخاص بك هنا (محفوظ بأمان في Keychain)", "Paste your API key here (stored securely in Keychain)") }
    public var customBaseURLLabel: String { t("رابط الخادم (Base URL)", "Base URL") }
    public var testConnection: String { t("اختبار الاتصال", "Test Connection") }
    public var testingConnection: String { t("جارٍ الاختبار...", "Testing...") }
    public var connectionSuccess: String { t("تم الاتصال بنجاح!", "Connected successfully!") }

    // MARK: - Automatic Free Provider
    public var automaticFree: String { t("تلقائي (مجاني)", "Automatic (free)") }
    public var automaticFreeHint: String { t("موديلات مجانية بدون مفتاح ولا تسجيل. نص فقط.", "Free models, no key and no account. Text only.") }
    public var freeSourceConsentTitle: String { t("كيف تريد تشغيل الذكاء الاصطناعي؟", "How do you want to run AI?") }
    public var freeSourceConsentText: String {
        t("المصدر المجاني (Kilo) قد يحفظ مزوّدوه نصوصك ويستخدمونها لتحسين خدماتهم.", "The free source (Kilo) may use providers that store your text to improve their services.")
    }
    public var useFreeSource: String { t("استخدم المصدر المجاني", "Use the free source") }
    public var freeSourceAllowed: String { t("وافقت على المصدر المجاني", "You allowed the free source") }
    public var revokeConsent: String { t("سحب الموافقة", "Revoke") }

    // MARK: - OpenRouter Sign-in
    public var signInWithOpenRouter: String { t("تسجيل الدخول عبر OpenRouter", "Sign in with OpenRouter") }
    public var signInHint: String { t("حساب مجاني يفتح موديلات مجانية أكثر، بدون نسخ مفاتيح.", "A free account unlocks more free models, with no keys to copy.") }
    public var signedInWithOpenRouter: String { t("OpenRouter متصل", "OpenRouter is connected") }
    public var signOut: String { t("تسجيل الخروج", "Sign out") }
    public var signInWaiting: String { t("أكمل تسجيل الدخول في المتصفح...", "Finish signing in in your browser...") }
    public var signInUseCode: String { t("لم يرجع المتصفح؟ استخدم رمزاً", "Browser did not return? Use a code") }
    public var signInCodePlaceholder: String { t("ألصق الرمز الظاهر في المتصفح", "Paste the code shown in the browser") }
    public var signInFinishing: String { t("جارٍ إكمال الدخول...", "Finishing sign-in...") }
    public var signInClosePage: String { t("تم. يمكنك إغلاق هذه الصفحة والعودة إلى RitalAI.", "Done. You can close this page and return to RitalAI.") }
    public var signInTimedOut: String { t("انتهت مهلة تسجيل الدخول. حاول مرة أخرى.", "Sign-in timed out. Try again.") }
    public var signInInvalidCode: String { t("الرمز غير صحيح أو انتهت صلاحيته. ابدأ من جديد.", "The code is wrong or has expired. Start again.") }
    public var signInFailed: String { t("تعذّر تسجيل الدخول. حاول مرة أخرى.", "Could not sign in. Try again.") }

    // MARK: - Simple Key Entry & Test
    public var pasteKeyTitle: String { t("لصق مفتاح", "Paste a key") }
    public var pasteKeyPlaceholder: String { t("ألصق أي مفتاح ونتعرّف على مزوّده تلقائياً", "Paste any key, the provider is detected") }
    public func keyDetected(_ provider: String) -> String { t("مفتاح \(provider)", "\(provider) key") }
    public var keyNotRecognized: String {
        t("لم نتعرّف على مزوّد هذا المفتاح. اختر المزوّد من الإعدادات المتقدمة ثم ألصقه.", "This key's provider was not recognized. Choose the provider under Advanced, then paste it.")
    }
    /// Provider name without the note in brackets.
    public func shortName(for provider: AIProvider) -> String {
        if provider == .auto { return automaticFree }
        return provider.displayName.components(separatedBy: " (").first ?? provider.displayName
    }
    public var recommendedBadge: String { t("موصى به", "RECOMMENDED") }
    public var advancedSettings: String { t("إعدادات متقدمة", "Advanced") }
    public var freeLLMAPIPreset: String { t("إعداد FreeLLMAPI المحلي", "Use local FreeLLMAPI") }
    public func connectionWorked(model: String, milliseconds: Int) -> String {
        t("يعمل: \(model) خلال \(milliseconds) م.ث", "Works: \(model) in \(milliseconds) ms")
    }
    public func connectionWorkedWithDefault(model: String, milliseconds: Int) -> String {
        t("الموديل المختار غير متاح، فاستخدمنا \(model) (\(milliseconds) م.ث)", "Your model is unavailable, so \(model) was used (\(milliseconds) ms)")
    }

    // MARK: - AI Errors
    public var errorDetails: String { t("التفاصيل", "Details") }
    public func message(for kind: AIErrorKind) -> String {
        switch kind {
        case .missingKey: return t("هذا المزوّد يحتاج مفتاح API.", "This provider needs an API key.")
        case .badKey: return t("المفتاح غير صحيح أو لا يملك صلاحية.", "The key is wrong or not allowed to do this.")
        case .limitReached: return t("وصلت إلى حد الاستخدام. انتظر قليلاً ثم حاول.", "Usage limit reached. Wait a little, then try again.")
        case .noCredit: return t("لا يوجد رصيد كافٍ في حساب المزوّد.", "Your account with this provider has no credit.")
        case .modelUnavailable: return t("هذا الموديل غير متاح. اختر موديلاً آخر.", "This model is not available. Choose another one.")
        case .timeout: return t("لم يرد الخادم في الوقت المحدد. حاول مرة أخرى.", "The server took too long to answer. Try again.")
        case .offline: return t("تعذّر الوصول إلى الخادم. تحقق من اتصالك.", "Could not reach the server. Check your connection.")
        case .serverError: return t("توجد مشكلة في الخدمة الآن. حاول بعد قليل.", "The service has a problem right now. Try again soon.")
        case .consentRequired: return freeSourceConsentText
        case .freeLimitReached: return t("انتهى الحد المجاني. انتظر قليلاً أو سجّل الدخول عبر OpenRouter.", "Free limit reached. Wait a little or sign in with OpenRouter.")
        case .freeUnavailable: return t("المصدر المجاني غير متاح الآن. سجّل الدخول عبر OpenRouter أو حاول لاحقاً.", "The free source is unavailable right now. Sign in with OpenRouter or try later.")
        case .freeTextOnly: return t("المصدر المجاني للنص فقط. للصور سجّل الدخول أو أضف مفتاحاً.", "The free source is text only. For images, sign in or add a key.")
        case .other: return t("تعذّر إكمال الطلب.", "The request could not be completed.")
        }
    }
    public var emptyTextNotice: String { t("اكتب نصاً أو حدّده أولاً.", "Type or select some text first.") }
    public var screenPermissionNeeded: String {
        t("فعّل صلاحية تسجيل الشاشة لـ RitalAI من إعدادات النظام ثم أعد المحاولة.", "Allow Screen Recording for RitalAI in System Settings, then try again.")
    }

    // MARK: - Shortcuts & Bubble Settings
    public var quickPanelShortcutLabel: String { t("اختصار فتح اللوحة عند الماوس", "Quick Panel at Mouse Shortcut") }
    public var captureShortcutLabel: String { t("اختصار تحديد الشاشة", "Circle to Search Shortcut") }
    public var pressNewShortcut: String { t("اضغط الاختصار الجديد...", "Press new shortcut...") }
    public var clickToRecord: String { t("اضغط للتغيير", "Click to record") }
    public var resetDefaults: String { t("استعادة الافتراضي", "Reset Defaults") }
    public var bubbleOpacityLabel: String { t("شفافية الأيقونة الجانبية", "Floating Bubble Opacity") }
    public var defaultTranslateLabel: String { t("لغة الترجمة الافتراضية", "Default Translation Target") }
    public var compactBarModeLabel: String { t("شريط خيارات عائم وبسيط", "Compact Floating Action Bar") }
    public var dragToSelectLabel: String { t("سحب الأيقونة على النص لتحديده تلقائياً", "Drag Bubble onto Text to Auto-Select") }
    public var expandPanel: String { t("توسيع", "Expand") }
    public var collapsePanel: String { t("الوضع البسيط", "Compact") }
    public var selectedTextBadge: String { t("نص محدّد", "Selected text") }
    public var noTextAtDropNotice: String {
        t("لم يُعثر على نص في موضع الإفلات — يمكنك اللصق أو استخدام التحديد من الشاشة", "No text found at drop point — paste text or use Circle to Search")
    }
    public var refreshModels: String { t("تحديث الموديلات", "Refresh Models") }
    public var refreshingModels: String { t("جارٍ جلب أحدث الموديلات...", "Fetching latest models...") }
    public func modelsUpdatedLabel(count: Int, isLive: Bool) -> String {
        if isLive {
            return t("محدّث مباشرةً • \(count) موديل", "Live • \(count) models")
        }
        return t("قائمة افتراضية • \(count) موديل", "Default • \(count) models")
    }
    public var searchModelsPlaceholder: String {
        t("ابحث عن موديل (مثال: gemini-4, gpt-6, claude-5)...", "Search models (e.g. gemini-4, gpt-6, claude-5)...")
    }
    public var accessibilityRequiredForDrop: String {
        t("فعّل صلاحية «إمكانية الوصول» لتحديد النص تلقائياً عند السحب (أو أعد تفعيلها بعد التحديث)", "Enable Accessibility permission for drag-to-select (or re-toggle it after an update)")
    }
    public var enableNow: String { t("تفعيل الآن", "Enable Now") }
    public var ocrCapturedNotice: String {
        t("تم استخراج النص تلقائياً من موضع الإفلات عبر الرؤية", "Text extracted from drop area via Vision OCR")
    }

    // MARK: - Custom Prompts Settings
    public var promptTitlePlaceholder: String { t("اسم الأمر (مثال: تلخيص بنقاط)", "Title (e.g. Bullet Summary)") }
    public var promptInstructionPlaceholder: String { t("التعليمات للنموذج...", "Instruction for the AI model...") }

    // MARK: - Permissions & Language
    public var uiLanguageLabel: String { t("لغة الواجهة", "Interface Language") }
    public var accessibilityTitle: String { t("إمكانية الوصول (Accessibility)", "Accessibility") }
    public var accessibilityDesc: String { t("مطلوبة لقراءة النص المحدّد واستبداله مباشرةً في التطبيقات الأخرى.", "Required to read selected text and replace it directly in other apps.") }
    public var screenRecordingTitle: String { t("تسجيل الشاشة (Screen Recording)", "Screen Recording") }
    public var screenRecordingDesc: String { t("مطلوبة لميزة التحديد من الشاشة (Circle to Search).", "Required for Circle to Search screen region capture.") }
    public var granted: String { t("مفعّلة", "Granted") }
    public var notGranted: String { t("غير مفعّلة", "Not Granted") }
    public var grantPermission: String { t("منح الصلاحية", "Grant Permission") }
    public var openSystemSettings: String { t("فتح الإعدادات", "Open Settings") }
    public var refreshStatus: String { t("تحديث الحالة", "Refresh Status") }
    public var restartApp: String { t("إعادة تشغيل التطبيق", "Restart App") }
    public var revealInFinder: String { t("إظهار التطبيق في Finder", "Show App in Finder") }
    public var accessibilityRegrantHint: String {
        t("إذا كانت مفعّلة مسبقاً وما زالت تظهر غير مفعّلة بعد التحديث، احذف RitalAI بزر (−) من إعدادات النظام ثم أضفه مجدداً.", "If already toggled on after an update, remove RitalAI with (−) in System Settings and re-add it.")
    }
    public var screenRecordingRestartHint: String {
        t("بعد تفعيل تسجيل الشاشة من إعدادات النظام، اضغط «إعادة تشغيل التطبيق» لتطبيق الصلاحية.", "After enabling Screen Recording in System Settings, click Restart App to apply it.")
    }
    public var appLocationLabel: String { t("مسار التطبيق الحالي", "Current App Path") }
    public var fastTranslationModelLabel: String { t("موديل سريع للترجمة (اختياري)", "Fast Translation Model (Optional)") }
    public var fastTranslationModelPlaceholder: String { t("اتركه فارغاً لاستخدام الموديل الأساسي", "Leave blank to use active model") }

    // MARK: - Appearance & Theme
    public var tabAppearance: String { t("المظهر والثيم", "Appearance") }
    public var appearanceModeLabel: String { t("وضع العرض", "Appearance Mode") }
    public var accentThemeLabel: String { t("لون الثيم", "Theme Color") }
    public var glassStyleLabel: String { t("نمط الخلفية", "Surface Style") }
    public var themePreviewTitle: String { t("معاينة سريعة", "Quick Preview") }

    // MARK: - Free Translation Services
    public var translationEngineLabel: String { t("خدمة الترجمة", "Translation Service") }
    public var libreTranslateURLLabel: String { t("رابط خادم LibreTranslate", "LibreTranslate Server URL") }

    public func title(for engine: TranslationEngine) -> String {
        switch engine {
        case .googleDirect: return t("جوجل المباشر", "Google Direct")
        case .appleOnDevice: return t("ترجمة أبل (محلي)", "Apple Translate")
        case .myMemory: return t("MyMemory (مجاني)", "MyMemory (Free)")
        case .libreTranslate: return "LibreTranslate"
        case .aiModel: return t("الذكاء الاصطناعي", "AI Model")
        }
    }

    public func shortTitle(for engine: TranslationEngine) -> String {
        switch engine {
        case .googleDirect: return t("جوجل", "Google")
        case .appleOnDevice: return t("أبل", "Apple")
        case .myMemory: return "MyMemory"
        case .libreTranslate: return "Libre"
        case .aiModel: return "AI"
        }
    }

    public var appleTranslateRequiresMacOS15: String {
        t("تتطلب ترجمة أبل المحلية نظام macOS 15 أو أحدث. اختر جوجل المباشر أو MyMemory.", "Apple On-Device Translation requires macOS 15 or newer. Switch to Google Direct or MyMemory.")
    }

    public var appleTranslateNotInstalled: String {
        t("حزمة اللغة غير مثبّتة بعد — جاري طلب التنزيل من النظام أو يمكنك استخدام جوجل المباشر.", "Language pack not installed yet — requesting download or switch to Google Direct.")
    }

    public var googleRateLimitedHint: String {
        t("تم تقييد طلبات جوجل مؤقتاً — يمكنك التبديل فوراً إلى ترجمة أبل أو MyMemory أو AI.", "Google Translate temporarily rate-limited — switch instantly to Apple Translate, MyMemory, or AI.")
    }

    public var translationServicesSection: String {
        t("خدمات الترجمة المتاحة", "Available Translation Services")
    }

    public var defaultBadge: String {
        t("افتراضي", "Default")
    }

    public var setAsDefault: String {
        t("تعيين كافتراضي", "Set Default")
    }

    public var chooseTranslationService: String {
        t("اختر خدمة الترجمة", "Choose Translation Service")
    }

    public var expandFullPanel: String {
        t("المزيد", "More")
    }

    public var backToIcons: String {
        t("رجوع للأيقونات", "Back to icons")
    }

    public var smartRecommendedBadge: String {
        t("مقترح", "Smart")
    }

    public var translatingStatus: String {
        t("جاري الترجمة...", "Translating...")
    }

    public var processingStatus: String {
        t("جاري المعالجة...", "Processing...")
    }

    public var tabExtensions: String {
        t("الإضافات", "Extensions")
    }

    public var scopeWord: String { t("كلمة", "Word") }
    public var scopeSentence: String { t("جملة", "Sentence") }
    public var scopeParagraph: String { t("فقرة", "Paragraph") }
    public var scopeOCR: String { "OCR" }

    public func title(for scope: TextScope) -> String {
        switch scope {
        case .word: return scopeWord
        case .sentence: return scopeSentence
        case .paragraph: return scopeParagraph
        }
    }

    public func title(for ext: BuiltInExtensionID) -> String {
        switch ext {
        case .dictionary: return t("القاموس الذكي", "Smart Dictionary")
        case .wikipedia: return t("ويكيبيديا الفورية", "Instant Wikipedia")
        case .readAloud: return t("النطق الصوتي", "Read Aloud")
        case .smartConverter: return t("المحولات الذكية", "Smart Converters")
        case .webSearch: return t("بحث الويب السريع", "Quick Web Search")
        }
    }

    public func subtitle(for ext: BuiltInExtensionID) -> String {
        switch ext {
        case .dictionary: return t("قاموس macOS المحلي + قواميس عامة + قاموسك الخاص", "Offline macOS Dictionary + Free Dictionary + Custom")
        case .wikipedia: return t("ملخصات فورية بالعربية والإنجليزية", "Instant Arabic & English summaries")
        case .readAloud: return t("قراءة الكلمات والجمل بصوت واضح", "Speak words and sentences clearly")
        case .smartConverter: return t("عملات، وحدات، حرارة، ألوان HEX، حسابات، JSON", "Currency, units, temp, HEX colors, math, JSON")
        case .webSearch: return t("بحث فوري عن النص المحدد", "Instant web lookup for selected text")
        }
    }

    public func extKindTitle(for kind: ExternalExtension.Kind) -> String {
        switch kind {
        case .urlTemplate: return t("رابط خارجي", "URL Template")
        case .jsonAPI: return t("JSON API", "JSON API")
        case .appleShortcut: return t("اختصار أبل", "Apple Shortcut")
        }
    }

    public var builtInExtensionsSection: String { t("القواميس والإضافات الذكية المدمجة", "Built-in Dictionaries & Smart Add-ons") }
    public var externalExtensionsSection: String { t("الإضافات الخارجية (.auraext)", "External Extensions (.auraext)") }
    public var customGlossariesSection: String { t("قواميس المستخدم المخصصة", "Custom Glossaries") }
    public var addExtension: String { t("إضافة", "Add") }
    public var importExtension: String { t("استيراد .auraext", "Import .auraext") }
    public var exportExtensions: String { t("تصدير .auraext", "Export .auraext") }
    public var importGlossary: String { t("استيراد CSV / JSON", "Import CSV / JSON") }
    public var clearGlossary: String { t("مسح القاموس", "Clear Glossary") }
    public var showInDockLabel: String { t("في الشريط", "In Dock") }
    public var speakAloud: String { t("نطق صوتي", "Speak") }
    public var stopSpeaking: String { t("إيقاف النطق", "Stop Speaking") }
    public var openInBrowser: String { t("فتح في المتصفح", "Open in Browser") }
    public var synonymsLabel: String { t("مرادفات", "Synonyms") }
    public var examplesLabel: String { t("أمثلة", "Examples") }
    public var originalTextLabel: String { t("الأصل", "Original") }
    public var noDictionaryMatch: String { t("لم يُعثر على تعريف مطابق لهذه العبارة.", "No matching dictionary entry found.") }
    public var preDragSelectionPreserved: String { t("تم الاحتفاظ بتحديدك اليدوي", "Manual selection preserved") }
    public var smartResultTitle: String { t("نتيجة ذكية", "Smart Result") }
    public var extensionNamePlaceholder: String { t("اسم الإضافة", "Extension name") }
    public var extensionEndpointPlaceholder: String { t("رابط يحتوي على {text} أو اسم الاختصار", "URL with {text} or Shortcut name") }
    public var extensionJsonPathPlaceholder: String { t("مسار JSON اختياري (مثال: data.result)", "Optional JSON path (e.g. data.result)") }
    public var glossaryTermPlaceholder: String { t("المصطلح", "Term") }
    public var glossaryDefinitionPlaceholder: String { t("التعريف أو الترجمة", "Definition or translation") }
    public var addTerm: String { t("إضافة مصطلح", "Add Term") }
    public func glossaryCount(_ n: Int) -> String {
        t("عدد المصطلحات المحفوظة: \(n)", "Saved glossary terms: \(n)")
    }

    public var autoPopupOnSelectionLabel: String {
        t("إظهار شريط الترجمة تلقائياً عند تحديد أي نص", "Auto-show Quick Translate popup on text selection")
    }

    public var autoPopupOnSelectionDesc: String {
        t("عند تحديد أي نص بالماوس في أي تطبيق، يظهر شريط أيقونات عائم للترجمة المباشرة بنقرة واحدة (مع دعم قائمة الزر الأيمن لـ macOS).", "Automatically floats the quick icon dock above any mouse-selected text for 1-click translation (plus macOS right-click Services).")
    }

    public var moreActions: String { t("المزيد", "More") }
    public var lessActions: String { t("أقل", "Less") }
    public var back: String { t("رجوع", "Back") }
    public var paste: String { t("لصق", "Paste") }
    public var askQuestion: String { t("اكتب سؤالك...", "Write your question...") }
    public var askAboutText: String { t("اسأل عن هذا النص...", "Ask about this text...") }
    public var noLanguageMatch: String { t("لا توجد لغة مطابقة", "No matching language") }
    public var translateOnDropLabel: String { t("ترجمة فورية بعد سحب الأيقونة وإفلاتها", "Translate immediately after a drop") }
    public var useCountsHint: String {
        t("ترتيب الأدوات يتعلّم من استخدامك محلياً فقط ولا يغادر جهازك.", "Action ranking learns from your usage locally only and never leaves your device.")
    }
    public var clearUseCounts: String { t("مسح سجل ترتيب الأدوات", "Clear action usage") }
    public var quickActionsHeader: String { t("إجراءات سريعة", "Quick Actions") }
    public var interactionSectionTitle: String { t("التفاعل الذكي والاختصارات", "Smart Interaction & Shortcuts") }
    public var bubbleSectionTitle: String { t("الأيقونة العائمة", "Floating Bubble") }
    public var providerSectionTitle: String { t("مزود الذكاء والموديل", "AI Provider & Model") }
    public var appearanceSectionTitle: String { t("الألوان والزجاج السائل", "Colors & Liquid Glass") }
    public var translateWithAuraService: String { t("ترجمة مباشرة بـ RitalAI", "Translate with RitalAI") }

    public var radialPopupSizeLabel: String { t("حجم دائرة الخيارات السريعة", "Quick Radial Menu Size") }
    public var sizeSmall: String { t("صغير", "Small") }
    public var sizeMedium: String { t("متوسط", "Medium") }
    public var sizeLarge: String { t("كبير", "Large") }

    public var getAPIKey: String { t("احصل على مفتاح", "Get API Key") }
    public var autoBestFreeModel: String { t("تلقائي — الموديل الموصى به", "Auto — Recommended Model") }
    public var autoBestFreeHint: String { t("ابحث عن موديل أو اتركه فارغاً للموصى به", "Search models or leave blank for the recommended one") }
    public func autoResolvedModelBadge(_ id: String) -> String {
        t("الموصى به: \(id)", "Recommended: \(id)")
    }
    public var saveModel: String { t("حفظ الموديل", "Save Model") }
    public var savedModelsSection: String { t("الموديلات المحفوظة", "Saved Models") }
    public var noSavedModelsYet: String {
        t("اختبر أي موديل بنجاح ثم اضغط «حفظ الموديل» لإضافته هنا.", "Test a model successfully, then click Save Model to store it here.")
    }
    public var modelNicknamePlaceholder: String { t("اسم مختصر للموديل (اختياري)", "Short label (optional)") }
    public var edit: String { t("تعديل", "Edit") }
    public var saveChanges: String { t("حفظ", "Save") }
    public var activeBadge: String { t("نشط", "Active") }
    public var useModel: String { t("استخدام", "Use") }
    public var customColorLabel: String { t("لون مخصص", "Custom Color") }
    public var moreToolsTitle: String { t("المزيد من الأدوات", "More Tools") }
    public var openFullPanelLabel: String { t("اللوحة الكاملة", "Full Panel") }

    // MARK: - Smart Language Picker
    public var changeLanguage: String { t("تغيير اللغة", "Change Language") }
    public var searchLanguagesPlaceholder: String { t("ابحث عن لغة...", "Search languages...") }
    public var pinnedLanguagesTitle: String { t("اللغات المثبّتة والمقترحة", "Pinned & Suggested") }
    public var allLanguagesTitle: String { t("كل اللغات", "All Languages") }
    public var pinLanguage: String { t("تثبيت اللغة", "Pin Language") }
    public var unpinLanguage: String { t("إلغاء التثبيت", "Unpin Language") }

    // MARK: - Service Customization
    public var servicesSectionTitle: String { t("تخصيص الخدمات وترتيبها", "Customize & Reorder Services") }
    public var servicesSectionSubtitle: String {
        t("فعّل أو أوقف أي خدمة، أعد ترتيبها، أو عدّل اسمها وتعليماتها.", "Toggle, reorder, rename, or edit instructions for any service.")
    }
    public var editService: String { t("تعديل الخدمة", "Edit Service") }
    public var serviceNamePlaceholder: String { t("اسم مخصص للخدمة (اختياري)", "Custom name (optional)") }
    public var servicePromptPlaceholder: String { t("تعليمات مخصصة للذكاء الاصطناعي (اختياري)", "Custom AI instruction (optional)") }
    public var resetDefault: String { t("استعادة الافتراضي", "Reset Default") }
    public var moveUp: String { t("تحريك لأعلى", "Move Up") }
    public var moveDown: String { t("تحريك لأسفل", "Move Down") }
    public var customizedBadge: String { t("مخصّص", "Custom") }

    // MARK: - Auto-Updates & Launch at Login
    public var updatesSectionTitle: String { t("التحديثات التلقائية من GitHub", "GitHub Auto-Updates") }
    public var autoCheckUpdatesLabel: String { t("التحقق التلقائي من التحديثات عند التشغيل", "Automatically check for updates on launch") }
    public var checkForUpdates: String { t("التحقق الآن", "Check Now") }
    public var checkingUpdates: String { t("جارٍ التحقق...", "Checking...") }
    public var upToDateStatus: String { t("أنت تستخدم أحدث إصدار ✓", "You are up to date ✓") }
    public func updateAvailableTitle(_ version: String) -> String {
        t("تحديث جديد متاح: v\(version)", "Update available: v\(version)")
    }
    public var downloadAndInstall: String { t("تحديث الآن", "Download & Install") }
    public var downloadingUpdate: String { t("جارٍ تنزيل التحديث...", "Downloading update...") }
    public var installingUpdate: String { t("جارٍ التثبيت وإعادة التشغيل...", "Installing & relaunching...") }
    public var openReleasePage: String { t("صفحة الإصدار", "Release Page") }
    public func currentVersionLabel(_ version: String) -> String {
        t("الإصدار الحالي: v\(version)", "Current version: v\(version)")
    }
    public var systemSectionTitle: String { t("النظام والتشغيل", "System & Startup") }
    public var launchAtLoginTitle: String { t("التشغيل تلقائياً مع بدء النظام", "Launch automatically at login") }
    public var launchAtLoginDesc: String {
        t("يبدأ RitalAI في الخلفية فور تسجيل دخولك إلى النظام.", "Starts RitalAI automatically in the background when you sign in.")
    }

    public func settingsSubtitle(for tab: Int) -> String {
        switch tab {
        case 0: return t("اربط مفاتيح API واختر الموديل الأسرع والأذكى", "Connect API keys and pick the fastest, smartest model")
        case 1: return t("تحكّم في الظهور التلقائي عند التحديد، الاختصارات، ومحركات الترجمة", "Configure auto-popup translation, shortcuts, and engines")
        case 2: return t("أنشئ أوامر ذكاء مخصّصة متاحة بنقرة واحدة", "Build custom 1-click AI instructions for your workflow")
        case 3: return t("إعداد لغة الواجهة وصلاحيات النظام لإمكانية الوصول والشاشة", "Set UI language and grant macOS Accessibility & Screen permissions")
        case 4: return t("خصّص الألوان والزجاج السائل وشاهد المعاينة المباشرة", "Customize accent themes and Liquid Glass with live preview")
        case 5: return t("أدر القواميس الذكية، الإضافات الخارجية، وقواميسك الخاصة", "Manage built-in dictionaries, external .auraext add-ons, and glossaries")
        default: return ""
        }
    }

    public func subtitle(for engine: TranslationEngine, activeModel: String) -> String {
        switch engine {
        case .googleDirect:
            return t("مجاني • سريع جداً (جوجل)", "Free • Ultra-fast (Google)")
        case .appleOnDevice:
            return t("محلي على الجهاز • macOS 15+", "On-device • macOS 15+")
        case .myMemory:
            return t("مجاني • 5000 حرف/يوم", "Free • 5000 chars/day")
        case .libreTranslate:
            return t("خادم خاص • مفتوح المصدر", "Self-hosted • Open Source")
        case .aiModel:
            return t("موديل الذكاء (\(activeModel))", "AI Model (\(activeModel))")
        }
    }

    public func title(for mode: AppearanceMode) -> String {
        switch mode {
        case .system: return t("تلقائي", "System")
        case .dark: return t("داكن", "Dark")
        case .light: return t("فاتح", "Light")
        }
    }

    public func title(for style: GlassStyle) -> String {
        switch style {
        case .liquidGlass: return t("زجاج سائل", "Liquid Glass")
        case .glass: return t("زجاجي", "Glass")
        case .translucent: return t("شفاف", "Translucent")
        case .solid: return t("صلب", "Solid")
        }
    }

    public func title(for theme: AccentTheme) -> String {
        switch theme {
        case .aura: return t("أورا", "Aura")
        case .ocean: return t("أزرق", "Ocean")
        case .emerald: return t("زمردي", "Emerald")
        case .sunset: return t("غروب", "Sunset")
        case .royal: return t("بنفسجي", "Royal")
        case .graphite: return t("رمادي", "Graphite")
        case .pureWhite: return t("أبيض نقي", "Pure White")
        case .pureBlack: return t("أسود فاحم", "Pure Black")
        case .custom: return t("مخصص", "Custom")
        }
    }
}
