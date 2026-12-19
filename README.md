<div align="center">
  <img src="docs/logo.png" width="112" height="112" alt="RitalAI Logo" />
  <h1>RitalAI — للترجمة الذكية وأدوات الكتابة</h1>
  <p><strong>مساعد ترجمة وكتابة عائم فائق السرعة لنظامي macOS و Windows</strong><br/>Fast Floating Translation, Smart Orbit Menu &amp; AI Writing Desktop Assistant</p>

  <p>
    <a href="https://github.com/Esl4mali/RitalAI/releases/latest"><img src="https://img.shields.io/badge/Download-Latest%20Release-22D3EE?style=for-the-badge&logo=github" alt="Download Latest Release" /></a>
    <a href="https://github.com/Esl4mali/RitalAI/releases"><img src="https://img.shields.io/github/downloads/Esl4mali/RitalAI/total?style=for-the-badge&color=10B981&label=Downloads" alt="Total Downloads" /></a>
    <a href="https://github.com/Esl4mali/RitalAI/actions/workflows/ci.yml"><img src="https://github.com/Esl4mali/RitalAI/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Universal-0E1420?style=flat-square&logo=apple" alt="macOS Universal" />
    <img src="https://img.shields.io/badge/Windows-10%2F11%20Tauri%20v2-0E1420?style=flat-square&logo=windows" alt="Windows Tauri v2" />
    <img src="https://img.shields.io/badge/License-MIT-6366F1?style=flat-square" alt="MIT License" />
  </p>
</div>

---

## التحميل المباشر والتثبيت السريع | Download & Quick Install

احصل على أحدث إصدار جاهز مباشرةً من صفحة **[GitHub Releases](https://github.com/Esl4mali/RitalAI/releases/latest)**:

| النظام | رابط التحميل المباشر | خطوات التثبيت السريعة |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon & Intel — Universal) | [**⬇️ تحميل RitalAI-1.0.0.dmg**](https://github.com/Esl4mali/RitalAI/releases/latest/download/RitalAI-1.0.0.dmg) | 1. افتح الملف واسحب `RitalAI.app` إلى مجلد `Applications`.<br/>2. عند أول تشغيل اضغط بزر الفأرة الأيمن ← **فتح (Open)** (أو *Open Anyway* من الخصوصية والأمان).<br/>3. فعّل صلاحية **إمكانية الوصول** و**تسجيل الشاشة** لتفعيل السحب والتقاط الشاشة. |
| **Windows 10 / 11** (x64 — Tauri v2) | [**⬇️ صفحة الإصدارات (.exe / .msi)**](https://github.com/Esl4mali/RitalAI/releases/latest) | 1. حمّل مثبّت `RitalAI_*_x64-setup.exe` أو `.msi` من آخر إصدار.<br/>2. شغّل المثبّت واتبع الخطوات البسيطة.<br/>3. سيظهر **RitalAI** في شريط المهام مع أيقونته العائمة الجانبية واختصار `Alt + Space`. |

> **ملاحظة:** يمكنك البدء فوراً بالترجمة المجانية عبر **Google Direct** أو **MyMemory** أو **Apple On-Device** (على macOS 15+) **دون الحاجة لإدخال أي مفتاح API**، ثم إضافة مفتاحك الخاص متى أردت لتفعيل أدوات الذكاء الاصطناعي الكاملة.

---

## طريقة الاستخدام بالصور | Usage Walkthrough & Screenshots

### 1. الأيقونة العائمة والسحب والإفلات + القائمة المدارية الدائرية
تستقر الأيقونة الجانبية بنصف حجمها على حافة الشاشة وتنزلق بالكامل عند التمرير. اسحبها وأفلتها فوق أي نص لالتقاط **الفقرة كاملةً** تلقائياً، أو حدّد أي نص يدوياً لتظهر **القائمة المدارية الدائرية (`A ↔ ع` في الوسط)** بخياراتها السريعة.

<p align="center">
  <img src="docs/screenshots/radial-menu.png" width="680" alt="RitalAI Radial Orbit Menu & Floating Bubble" />
</p>

### 2. الترجمة الفورية والتبديل بنقرة واحدة بين المحركات
عند الضغط على الترجمة تتحوّل الدائرة بسلاسة إلى بطاقة OLED ديناميكية مع **تبديل فوري بنقرة واحدة** بين محركات الترجمة (`Google`، `Apple`، `MyMemory`، `LibreTranslate`، `AI Model`) وحفظ المحرك المختار افتراضياً، إضافةً لخيارات النسخ والاستبدال والنطق الصوتي.

<p align="center">
  <img src="docs/screenshots/translation-result.png" width="540" alt="RitalAI Translation Result & Engine Switcher" />
</p>

### 3. قائمة «المزيد» والإضافات الخارجية
اضغط أيقونة «المزيد» داخل الدائرة لفتح جميع أدوات الكتابة (تغيير النبرة، الرد الذكي، التوسيع، الشرح)، والقواميس المدمجة (القاموس الذكي، ويكيبيديا، القراءة الصوتية)، والإضافات الخارجية مثل **معجم المعاني** و**Reverso Context** و**Perplexity AI**.

<p align="center">
  <img src="docs/screenshots/more-tools-panel.png" width="520" alt="RitalAI More Tools & Extensions Panel" />
</p>

### 4. المحولات الذكية والقواميس الفورية (دون إنترنت)
يكتشف **RitalAI** تلقائياً أكواد الألوان `HEX`، والعملات (`$250`، `SAR`، `EUR`، `EGP`...)، والوحدات ودرجات الحرارة، والمعادلات الحسابية، وملفات `JSON`، ليعرض لك بطاقة تحويل ذكية فورية.

<p align="center">
  <img src="docs/screenshots/smart-converter-card.png" width="500" alt="RitalAI Smart Converter Card" />
</p>

### 5. اللوحة السريعة (`⌥ Space` / `Alt + Space`)
تظهر مباشرةً عند مؤشر الماوس مع النص المحدّد، وتضم شريطاً مختصراً من سطرين لجميع الخدمات، ومبدّل الموديلات المحفوظة، و«اسأل AI» مع محادثة متابعة، وسجل آخر 30 عملية.

<p align="center">
  <img src="docs/screenshots/quick-panel.png" width="490" alt="RitalAI Quick Panel" />
</p>

### 6. مزودات الذكاء الـ 10 والقائمة الذكية للموديلات
يدعم **RitalAI** عشرة مزودات بشعاراتها الأصلية مع رابط مباشر **`Get API Key ↗`**، وقائمة موديلات واحدة ذكية تتيح البحث المباشر أو **تركها فارغة لاختيار أفضل موديل مجاني تلقائياً**، مع حفظ وتعديل وحذف عدد غير محدود من الموديلات.

<p align="center">
  <img src="docs/screenshots/settings-providers.png" width="760" alt="RitalAI AI Providers & Smart Model Dropdown" />
</p>

### 7. الاختصارات والفقاعة العائمة والتفاعل الذكي
تحكّم في تفعيل أو إيقاف الظهور التلقائي عند تحديد النص، وحجم دائرة الخيارات السريعة (`75%–135%`)، وسحب الأيقونة لتحديد الفقرة كاملةً، وشفافية الفقاعة الجانبية، ومحركات الترجمة الـ 5 واختيار المحرك الافتراضي.

<p align="center">
  <img src="docs/screenshots/settings-shortcuts-engines.png" width="760" alt="RitalAI Shortcuts & Translation Engines" />
</p>

### 8. استوديو المظهر OLED Obsidian والثيمات والألوان
اختر بين الوضع الداكن أو الفاتح أو التلقائي، وخصّص الألوان بين عدة ثيمات تشمل **الأبيض النقي** و**الأسود الفاحم** و**منتقي لون مخصّص**، مع 4 أنماط زجاجية وشريط للتحكم بحجم الدائرة (`75%–135%`) ومعاينة مباشرة.

<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="760" alt="RitalAI Appearance Studio" />
</p>

---

## جميع الخيارات والمزايا | Complete Options & Features

### طرق التفعيل والتحكم
| الطريقة | الوصف |
| :--- | :--- |
| **أيقونة الحافة العائمة** | نصف ظاهرة عند حافة الشاشة اليمنى أو اليسرى بشفافية قابلة للتخصيص، تظهر بالكامل عند التمرير عليها. |
| **السحب والإفلات (Paragraph Default)** | اسحب الأيقونة فوق أي نص لإبراز والتقاط **الفقرة كاملةً** تلقائياً (أو التبديل بين كلمة / جملة / فقرة). |
| **البوب أب التلقائي عند التحديد** | قابل للتفعيل أو الإغلاق من الإعدادات — يعرض القائمة الدائرية فور تحديد أي نص مع احترام التحديد اليدوي فقط. |
| **قائمة النقر بالزر الأيمن (macOS)** | خدمة النظام المدمجة `Translate with RitalAI` تعمل داخل أي تطبيق. |
| **اختصارات لوحة المفاتيح** | فتح اللوحة السريعة أو القائمة المدارية أو التقاط الشاشة فوراً من أي مكان. |

### اختصارات لوحة المفاتيح الافتراضية
| الإجراء | macOS | Windows |
| :--- | :---: | :---: |
| فتح اللوحة السريعة | `⌥ Space` | `Alt + Space` |
| فتح القائمة المدارية للنص المحدّد | سحب الأيقونة / التحديد | `Alt + Shift + T` |
| التقاط الشاشة والبحث البصري (OCR) | `⌥ ⇧ S` | — |
| إغلاق النافذة المنبثقة | `Esc` | `Esc` |

### أدوات الكتابة والترجمة
- **الترجمة الفورية (5 محركات):** `Google Direct` (فائق السرعة)، `Apple On-Device` (محلي على macOS 15+)، `MyMemory`، `LibreTranslate` (خادم خاص)، و`AI Model`.
- **أدوات التحرير بالذكاء الاصطناعي:** تصحيح القواعد والإملاء، إعادة الصياغة، تغيير النبرة (11 نبرة)، التلخيص، التوسيع، الشرح، الرد الذكي، الصياغة البديلة، «اسأل AI» مع محادثة متابعة، وأوامر مخصّصة (مثل التشكيل الكامل للنص).
- **الإجراءات المباشرة:** زر **استبدال النص** (يلصق النتيجة مكان النص الأصلي مع حفظ الحافظة)، نسخ بضغطة واحدة، وقراءة صوتية (`TTS`).
- **الاتجاه التلقائي:** دعم كامل للعربية من اليمين لليسار (`RTL`) والإنجليزية من اليسار لليمين (`LTR`) تلقائياً حسب محتوى النص.

### مزودات الذكاء الاصطناعي المدعومة (BYOK — 10 مزودات)
`Google Gemini` • `OpenAI` • `Anthropic Claude` • `OpenRouter` • `DeepSeek` • `xAI (Grok)` • `Groq` • `Mistral AI` • `Ollama (محلي)` • `Custom (OpenAI-Compatible)`

- رابط **`Get API Key ↗`** مباشر لكل مزود.
- جلب قائمة الموديلات حيّاً من المزود مع بحث فوري ووضع **تلقائي لأفضل موديل مجاني** عند ترك الخانة فارغة.
- حفظ المفاتيح بأمان في **macOS Keychain** / **Windows Credential Manager**.
- حفظ وإدارة عدة موديلات مخصّصة (إضافة، تفعيل، تعديل، حذف) والتبديل بينها من اللوحة السريعة.

### القواميس والمحولات الذكية والإضافات (`.auraext`)
- قاموس النظام المحلي (macOS) + **Free Dictionary API** + ملخصات **ويكيبيديا** (عربي / إنجليزي).
- كشف وتحويل فوري دون إنترنت: **ألوان HEX/RGB/HSL**، **العملات**، **الوحدات ودرجات الحرارة**، **المعادلات الحسابية**، وتنسيق **JSON**.
- دعم استيراد قواميس مخصّصة (`CSV` / `JSON`) وإضافات خارجية بصيغة `.auraext` (`URL Template` / `JSON API` / `Apple Shortcuts`).

---

## للمطورين وسهولة التحديثات | Architecture & Releases

```text
RitalAI/
├── Sources/                # تطبيق macOS الأصلي (Swift / SwiftUI / AppKit)
├── Tests/                  # اختبارات نواة التطبيق على macOS
├── windows/                # تطبيق Windows عبر Tauri v2 (React 19 + TS + Tailwind + Rust)
│   ├── src/                # 4 نوافذ: bubble, radial, quick, settings
│   └── src-tauri/          # خلفية Rust + تكامل Win32 / UI Automation
├── docs/                   # الشعار ولقطات الشاشة الـ 8 الحقيقية
├── scripts/                # build_app.sh, build_dmg.sh, release.sh, generate_windows_icons.py
└── .github/workflows/      # بناء آلي لـ macOS و Windows وإصدار GitHub Releases
```

### بناء نسخة macOS محلياً
```bash
./scripts/build_app.sh          # بناء Universal وتثبيت /Applications/RitalAI.app
./scripts/build_dmg.sh          # إنشاء ملف التوزيع build/RitalAI-<VERSION>.dmg
```

### بناء نسخة Windows (Tauri v2)
```bash
cd windows
npm install
npm run dev                     # معاينة الواجهة (?window=settings / ?window=radial)
npm run build                   # التحقق من TypeScript وبناء حزمة الإنتاج
cd src-tauri && cargo test      # تشغيل اختبارات Rust
npm run tauri build             # (على Windows) لإنتاج .exe و .msi
```

### إصدار تحديث جديد لـ macOS و Windows بأمر واحد
```bash
./scripts/release.sh 1.1.0 "وصف مختصر للتحديثات الجديدة"
```
يحدّث السكربت رقم الإصدار في جميع الملفات (`VERSION`, `package.json`, `tauri.conf.json`, `Cargo.toml`)، ويعيد بناء ملف `.dmg` وتحديث اللقطات، ويدفع الوسم `v1.1.0` لتقوم **GitHub Actions** ببناء وإرفاق مثبّتات Windows (`.exe` و`.msi`) تلقائياً في نفس الإصدار!

---

## الترخيص | License

مشروع مفتوح المصدر تحت رخصة [MIT License](LICENSE).
