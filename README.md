<div align="center">
  <img src="docs/logo.png" width="112" height="112" alt="RitalAI Logo" />
  <h1>RitalAI — للترجمة الذكية وأدوات الكتابة</h1>
  <p><strong>تطبيق سطحي فائق السرعة للترجمة والذكاء الاصطناعي على macOS و Windows</strong><br/>Fast Floating Translation, Smart Orbit Menu &amp; AI Writing Assistant</p>

  <p>
    <a href="https://github.com/Esl4mali/RitalAI/releases"><img src="https://img.shields.io/badge/Download-Latest%20Release-22D3EE?style=for-the-badge&logo=github" alt="Download Latest Release" /></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Universal-0E1420?style=for-the-badge&logo=apple" alt="macOS Universal" />
    <img src="https://img.shields.io/badge/Windows-10%2F11%20Tauri%20v2-0E1420?style=for-the-badge&logo=windows" alt="Windows Tauri v2" />
    <img src="https://img.shields.io/badge/License-MIT-6366F1?style=for-the-badge" alt="MIT License" />
  </p>
</div>

---

## التحميل المباشر | Download

انتقل إلى صفحة **[GitHub Releases](../../releases)** لتحميل آخر إصدار جاهز:

| النظام | الملف | الملاحظات |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon & Intel) | `RitalAI-1.0.0.dmg` | اسحب `RitalAI.app` إلى مجلد `Applications`. عند الفتح لأول مرة اضغط بزر الفأرة الأيمن ← **فتح (Open)**. |
| **Windows 10 / 11** (x64) | `RitalAI-Setup.exe` / `.msi` | مبني عبر **Tauri v2** (أداء Rust فائق + واجهة React/Motion ناعمة). يُبنى تلقائياً عبر GitHub Actions عند كل إصدار. |

---

## لقطات من داخل التطبيق | Screenshots

### 1. القائمة المدارية الدائرية والأيقونة العائمة | Radial Orbit Menu & Edge-Peek Bubble
<p align="center">
  <img src="docs/screenshots/radial-menu.png" width="660" alt="RitalAI Radial Orbit Menu" />
</p>

### 2. بطاقة الترجمة الفورية ومبدّل المحركات | Instant Translation & Engine Switcher
<p align="center">
  <img src="docs/screenshots/translation-result.png" width="520" alt="RitalAI Translation Result" />
</p>

### 3. اللوحة السريعة | Quick Panel (Spotlight Mode)
<p align="center">
  <img src="docs/screenshots/quick-panel.png" width="490" alt="RitalAI Quick Panel" />
</p>

### 4. إعدادات مزودات الذكاء الاصطناعي والموديلات المحفوظة | AI Providers & Smart Model Dropdown
<p align="center">
  <img src="docs/screenshots/settings-providers.png" width="760" alt="RitalAI AI Providers Settings" />
</p>

### 5. استوديو المظهر والثيمات (OLED Obsidian) | Appearance Studio
<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="760" alt="RitalAI Appearance Studio" />
</p>

---

## الميزات الرئيسية | Key Features

| الميزة | التفاصيل |
| :--- | :--- |
| **أيقونة جانبية عائمة ذكية** | تلتصق بنصف حجمها على حافة الشاشة وتظهر بالكامل عند تمرير الماوس. |
| **تحديد الفقرة بالسحب والإفلات** | عند سحب الدائرة العائمة وإفلاتها فوق أي نص تُلتقط **الفقرة كاملةً** تلقائياً (مع احترام التحديد اليدوي المسبق). |
| **قائمة مدارية دائرية (Radial Orbit)** | تتوسّطها أيقونة الترجمة التعبيرية `A ↔ ع` وتحيط بها خدمات التصحيح وإعادة الصياغة والتلخيص والتحويل الذكي/القاموس والمزيد، مع تحجيم مرن (`75%–135%`). |
| **5 محركات ترجمة مع تبديل فوري** | `Google Direct`، `Apple On-Device` (macOS)، `MyMemory`، `LibreTranslate`، و`AI Model` — تبديل بنقرة واحدة مع حفظ الافتراضي. |
| **10 مزودات ذكاء اصطناعي (BYOK)** | Gemini، OpenAI، Anthropic، OpenRouter، DeepSeek، xAI، Groq، Mistral، Ollama (محلي)، وCustom — مع شعار كل مزود ورابط `Get API Key ↗`. |
| **قائمة موديلات ذكية + حفظ غير محدود** | بحث فوري داخل نفس القائمة، أو تركها فارغة لاختيار **أفضل موديل مجاني تلقائياً**، مع حفظ/تعديل/حذف عدة موديلات. |
| **مظهر OLED Obsidian فاخر** | خيارات **أبيض نقي** و**أسود نقي** و**منتقي لون مخصّص**، أنماط زجاجية متعددة، وتوجيه تلقائي للكتابة العربية `RTL` والإنجليزية `LTR`. |
| **قواميس ومحولات ذكية وإضافات `.auraext`** | قاموس النظام + Free Dictionary + ويكيبيديا + قراءة صوتية + كشف ألوان HEX وعملات ووحدات ومعادلات وJSON + قواميس CSV/JSON. |

---

## البنية والتطوير | Architecture & Development

```text
RitalAI/
├── Sources/                # تطبيق macOS الأصلي (Swift / SwiftUI / AppKit)
├── Tests/                  # اختبارات نواة التطبيق على macOS
├── windows/                # تطبيق Windows عبر Tauri v2 (React + TypeScript + Tailwind + Rust)
│   ├── src/                # 4 نوافذ: bubble, radial, quick, settings
│   └── src-tauri/          # خلفية Rust + تكامل Win32 / UI Automation
├── docs/                   # الشعار ولقطات الشاشة الحقيقية
├── scripts/                # سكربتات البناء، DMG، أيقونات Windows، والنشر/التحديث
└── .github/workflows/      # بناء آلي لـ macOS و Windows وإصدار GitHub Releases
```

### تشغيل وبناء نسخة macOS
```bash
./scripts/build_app.sh          # بناء Universal وتثبيت /Applications/RitalAI.app
./scripts/build_dmg.sh          # إنشاء ملف التوزيع build/RitalAI-<VERSION>.dmg
```

### تشغيل وبناء نسخة Windows (Tauri v2)
```bash
cd windows
npm install
npm run dev                     # معاينة الواجهة (أو ?window=settings / ?window=radial)
npm run build                   # التحقق من TypeScript وبناء حزمة الإنتاج
cd src-tauri && cargo test      # تشغيل اختبارات Rust للترجمة والمحولات والموديلات
npm run tauri build             # (على Windows) لإنتاج RitalAI-Setup.exe و .msi
```

---

## سهولة التحديث وإصدار نسخ جديدة | Easy Updates & Releases

لإصدار تحديث جديد لـ **macOS و Windows معاً** بأمر واحد فقط:

```bash
./scripts/release.sh 1.1.0 "وصف مختصر للتحديثات الجديدة"
```

يقوم السكربت تلقائياً بـ:
1. تحديث رقم الإصدار في `VERSION` و`windows/package.json` و`tauri.conf.json` و`Cargo.toml`.
2. إعادة بناء نسخة macOS Universal وملف `.dmg` وتحديث لقطات الشاشة.
3. عمل Commit ووسم `v1.1.0` ودفعه إلى GitHub مع إنشاء Release يرفع ملف `.dmg`.
4. تشغيل **GitHub Actions** تلقائياً لبناء نسخة Windows (`.exe` و`.msi`) وإرفاقها في نفس الإصدار!

### النشر لأول مرة على حسابك في GitHub
```bash
gh auth login
./scripts/publish_github.sh
```

---

## الترخيص | License

مشروع مفتوح المصدر تحت رخصة [MIT License](LICENSE).
