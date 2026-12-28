<div align="center">
  <img src="docs/logo.png" width="104" height="104" alt="شعار RitalAI" />
  <h1>RitalAI Translate</h1>
  <p><strong>مساعد ترجمة وكتابة ذكي فائق السرعة لأنظمة macOS و Windows و Android</strong></p>

  <p>
    <a href="https://github.com/Esl4mali/RitalAI/releases/latest"><img src="https://img.shields.io/badge/Download-v1.4.4-22D3EE?style=for-the-badge&logo=github" alt="Download v1.4.4" /></a>
    <a href="https://github.com/Esl4mali/RitalAI/releases"><img src="https://img.shields.io/github/downloads/Esl4mali/RitalAI/total?style=for-the-badge&color=10B981&label=Downloads" alt="Total Downloads" /></a>
    <a href="#english"><img src="https://img.shields.io/badge/%F0%9F%8C%90-English-1E293B?style=for-the-badge" alt="English Translation" /></a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Universal-0E1420?style=flat-square&logo=apple" alt="macOS Universal" />
    <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-0E1420?style=flat-square&logo=windows" alt="Windows x64" />
    <img src="https://img.shields.io/badge/Android-10%2B%20Kotlin%20Compose-0E1420?style=flat-square&logo=android" alt="Android 10+" />
    <img src="https://img.shields.io/badge/License-MIT-6366F1?style=flat-square" alt="MIT License" />
  </p>
</div>

---

<div dir="rtl">

## التحميل المباشر

| النظام | الملف | التثبيت |
| :--- | :--- | :--- |
| **macOS** (Apple و Intel) | [**RitalAI-1.4.5.dmg**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5.dmg) | اسحب التطبيق إلى مجلد التطبيقات. على **macOS 15 Sequoia والأحدث**: افتح التطبيق أولاً، ثم من **إعدادات النظام ← الخصوصية والأمان** اضغط **الفتح على أي حال (Open Anyway)** (أو نفّذ `xattr -cr /Applications/RitalAI.app`)، ثم فعّل صلاحيتي إمكانية الوصول وتسجيل الشاشة. |
| **Windows 10 / 11** (مثبّت) | [**RitalAI_1.4.5_x64-setup.exe**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI_1.4.5_x64-setup.exe) | شغّل المثبّت واتبع الخطوات، وسيعمل البرنامج مباشرةً في شريط المهام مع اختصار `Ctrl + Shift + Space`. |
| **Windows 10 / 11** (MSI) | [**RitalAI_1.4.5_x64_en-US.msi**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI_1.4.5_x64_en-US.msi) | حزمة التثبيت القياسية لأجهزة ويندوز. |
| **Android 10+** (`arm64-v8a` ~8.5 MB) | [**RitalAI-1.4.5-arm64-v8a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5-arm64-v8a.apk) | لمعظم هواتف أندرويد الحديثة. فعّل **الظهور فوق التطبيقات** و**إمكانية الوصول** لتفعيل السحب والإفلات الذكي للفقرة. |
| **Android 10+** (`armeabi-v7a` ~7.8 MB) | [**RitalAI-1.4.5-armeabi-v7a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5-armeabi-v7a.apk) | للأجهزة الأقدم بمعمارية `32-bit`. |

> **ملاحظة:** الترجمة المجانية عبر **Google** و**MyMemory** و**ترجمة Apple المحلية** (macOS 15+) و**ML Kit المحلية** (Android)، إضافةً إلى الوضع التلقائي المجاني **Automatic (`auto`)** بعد الموافقة المسبقة، تعمل **دون الحاجة إلى مفتاح API**. الإصدارات السابقة: [v1.3.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.3.0) • [v1.2.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.2) • [v1.2.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.1) • [v1.2.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.0) • [v1.1.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.1.1) • [v1.0.4](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4) • [v1.0.3](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.3) • [v1.0.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.2) • [v1.0.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.1) • [v1.0.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.0).
>
> **تحديثات Android:** يُثبّت التحديث الجديد فوق الإصدار القديم مباشرةً مع الحفاظ على بياناتك دون حذف التطبيق؛ لذلك تُوقّع إصدارات CI بالمفتاح نفسه عبر أسرار المستودع. الإصدارات القديمة التي وُقّعت بمفاتيح تجريبية مختلفة تحتاج إلى إعادة تثبيت يدوية مرة واحدة فقط.

---

## أبرز المزايا (إصدار `v1.4.4`)

- **بوب أب مدمج موحّد + لوحة كاملة متكاملة (`Quick Panel`):** بطاقة فورية مدمجة تنبثق من حافة الأيقونة مع ترتيب ذكي للخدمات، ولوحة كاملة أوسع للأسئلة العميقة والشرح والتوسيع والنبرة والأوامر المخصّصة ومتابعة الحوار بوضع إبداعي كامل (`isFastTask = false`) مع تجميع بث سلس بسرعة `60/120Hz`.
- **أيقونة عائمة وسحب وإفلات ذكي للفقرة:** تبقى الأيقونة ظاهرة دائرية بالكامل عند الخمول على macOS وWindows، وتنكمش على Android إلى كرة مصغّرة تحتفظ بالشعار، وتتحوّل عند السحب لمؤشر تصويب يبرز **الفقرة كاملةً** ويلتقطها تلقائياً عند الإفلات.
- **11 مزوّد ذكاء اصطناعي + وضع مجاني `auto` محدّث:** يتضمن `Automatic (Free)` عبر Kilo بالموديلات المجانية الأسرع والأدق (`nvidia/nemotron-3.5-super-vl:free` ثم `upstage/solar-mini-4-5-free` و`nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free` و`nvidia/nemotron-3.5-lightning:free` و`kilo-auto/free`) مع مهلة أول حرف 7 ثوانٍ وتجاوز تلقائي للموديل المتعثر 90 ثانية، بالإضافة إلى `Gemini` و`OpenAI` و`Anthropic` و`OpenRouter` (تسجيل دخول PKCE أو مفتاح) و`DeepSeek` و`xAI` و`Groq` و`Mistral` و`Ollama` المحلي و`Custom`.
- **5 محركات ترجمة + شريط لغات ذكي:** تبديل فوري بين `Google` و`Apple / ML Kit` (محلي دون إنترنت) و`MyMemory` و`LibreTranslate` وموديل الذكاء، مع إصلاح ترجمة الكلمات القصيرة على `Google Direct` وشريط لغات مرتّب ذكياً وقائمة 22 لغة بالبحث والتثبيت.
- **أمان وسلامة التحديثات (`Ed25519 + SHA-256`):** التحقق المزدوج من توقيع `Ed25519` (`.sig`) وبصمة `SHA-256` في محدّث macOS وWindows، وعزل تحديثات Android في مسار خاص، وحماية حقول كلمات المرور والحافظة السرية، ومنع إرسال `Ctrl+C` للطرفيات على Windows، وسياسة روابط صارمة ضد `SSRF` مع توثيق كامل في [THREAT-MODEL.md](THREAT-MODEL.md).
- **إتاحة وصول شاملة + تباين `WCAG` وموشن مرن:** تحسين تباين الوضع الفاتح وتباين الألوان المخصّصة، ودعم كامل لقارئات الشاشة والتنقل بلوحة المفاتيح (`VoiceOver` و`TalkBack` و`WAI-ARIA`)، وحركة Spring منضبطة تحترم تفضيل **تقليل الحركة (`Reduce Motion`)** على جميع المنصات.
- **تطبيق Android أصلي فائق الخفة (~8.5 MB):** مبني بـ **Kotlin + Jetpack Compose** مع دعم قائمة تحديد النص (`ACTION_PROCESS_TEXT`)، مربع الإعدادات السريعة (`Quick Tile`)، مشاركة الصور والنصوص، قراءة الصور `OCR` عبر خدمات Google Play، وحزم ترجمة `ML Kit` دون إنترنت.
- **أدوات الكتابة والقواميس والمحولات الذكية:** تصحيح، إعادة صياغة، 11 نبرة، تلخيص، شرح، رد ذكي، أوامر مخصّصة، استبدال مباشر للنص، قراءة صوتية، والتقاط الشاشة (`OCR`)، وقاموس النظام وويكيبيديا، ومحول فوري لـ `HEX` والعملات والوحدات والمعادلات و`JSON`، وإضافات `.auraext` وقواميس `CSV/TSV/JSON`.

---

## لقطات من داخل التطبيق (macOS)

<table align="center">
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/radial-menu.png" width="100%" alt="شبكة الخدمات والفقاعة العائمة" /><br/>
      <sub><b>الأيقونة العائمة وشبكة الخدمات (5 أعمدة)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/translation-result.png" width="100%" alt="بطاقة الترجمة الفورية" /><br/>
      <sub><b>الترجمة الفورية ومبدّل المحركات الـ 5</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/more-tools-panel.png" width="100%" alt="قائمة المزيد" /><br/>
      <sub><b>قائمة «المزيد» والإضافات الخارجية</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/smart-converter-card.png" width="100%" alt="المحوّل الذكي" /><br/>
      <sub><b>المحوّل الذكي للعملات والوحدات والألوان</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/quick-panel.png" width="100%" alt="اللوحة السريعة" /><br/>
      <sub><b>اللوحة السريعة ومبدّل الموديلات المحفوظة</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings-providers.png" width="100%" alt="إعدادات مزودات الذكاء" /><br/>
      <sub><b>مزودات الذكاء الـ 11 واختبار الاتصال وحفظ الموديل</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings-shortcuts-engines.png" width="100%" alt="الاختصارات والفقاعة" /><br/>
      <sub><b>إعدادات الاختصارات والفقاعة والتفاعل الذكي</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings-appearance.png" width="100%" alt="استوديو المظهر" /><br/>
      <sub><b>استوديو المظهر OLED Obsidian والثيمات والألوان</b></sub>
    </td>
  </tr>
</table>

---

## الاختصارات وطرق الوصول السريع

| الإجراء | macOS | Windows | Android |
| :--- | :---: | :---: | :---: |
| فتح اللوحة السريعة | `⌥ Space` | `Ctrl + Shift + Space` | أيقونة التطبيق / Quick Tile |
| التقاط فقرة وترجمتها | سحب الفقاعة أو التحديد | سحب الفقاعة / `Alt + Shift + T` | سحب الفقاعة فوق الفقرة / قائمة تحديد النص |
| قراءة النص من الصور (`OCR`) | `⌥ ⇧ S` | — | مشاركة الصورة أو زر `OCR` |

---

**الترخيص:** مفتوح المصدر تحت رخصة [MIT License](LICENSE).

</div>

---

<div id="english" dir="ltr">
<details>
<summary><strong>🌐 English Translation — Click to expand</strong></summary>

<br/>

### RitalAI Translate
A fast, security-hardened AI translation and writing assistant for **macOS**, **Windows**, and **Android**.

#### Direct Download
| Platform | Installer | Quick Install |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon & Intel) | [**RitalAI-1.4.5.dmg**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5.dmg) | Drag to `Applications`. **macOS 15 Sequoia+**: open the app once, then go to **System Settings → Privacy & Security → Open Anyway** (or run `xattr -cr /Applications/RitalAI.app`), then grant Accessibility & Screen Recording permissions. |
| **Windows 10 / 11** (Setup) | [**RitalAI_1.4.5_x64-setup.exe**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI_1.4.5_x64-setup.exe) | Run the setup wizard; **RitalAI** stays in your system tray with `Ctrl + Shift + Space`. |
| **Windows 10 / 11** (MSI) | [**RitalAI_1.4.5_x64_en-US.msi**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI_1.4.5_x64_en-US.msi) | Standard Windows Installer package. |
| **Android 10+** (`arm64-v8a` ~8.5 MB) | [**RitalAI-1.4.5-arm64-v8a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5-arm64-v8a.apk) | Modern 64-bit phones. Grant **Overlay** & **Accessibility** for smart drag-to-select paragraphs. |
| **Android 10+** (`armeabi-v7a` ~7.8 MB) | [**RitalAI-1.4.5-armeabi-v7a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.4.5/RitalAI-1.4.5-armeabi-v7a.apk) | Older 32-bit ARM devices. |

> Free translation works immediately **with no API key required** via Google, MyMemory, Apple On-Device (macOS 15+), ML Kit On-Device (Android), and the keyless **Automatic (`auto`)** mode (after explicit inline consent). Previous releases: [v1.3.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.3.0) • [v1.2.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.2) • [v1.2.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.1) • [v1.2.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.0) • [v1.1.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.1.1) • [v1.0.4](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4) • [v1.0.3](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.3) • [v1.0.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.2) • [v1.0.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.1) • [v1.0.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.0).
>
> **Android updates:** New APKs install directly over the old version while keeping your data — no need to uninstall. CI releases are signed with one stable key via repository secrets. Old builds signed with different ephemeral keys need a one-time manual reinstall.

#### Key Features (`v1.4.4`)
- **Unified Compact Popup + Full Quick Panel:** Edge-anchored compact action popup with smart action ranking, paired with a full Quick Panel that runs `Ask AI`, `Explain`, `Expand`, `Tone`, `Custom Prompts`, and `Follow-up` in full-depth mode (`isFastTask = false`) and streams smoothly at `60/120Hz` via 30ms coalescing.
- **Always-Visible Bubble & Smart Paragraph Capture:** Stays a full circle while idle on macOS and Windows, folds into a compact logo mini-orb on Android, turns into a crosshair on drag, highlights the paragraph, and captures/translates on drop.
- **11 AI Providers + Upgraded `auto` Free Stack:** Keyless `Automatic (Free)` via Kilo powered by benchmarked fast models (`nvidia/nemotron-3.5-super-vl:free`, `upstage/solar-mini-4-5-free`, `nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free`, `nvidia/nemotron-3.5-lightning:free`, `kilo-auto/free`) with a 7s first-visible-token timeout and 90s demotion, plus `Gemini`, `OpenAI`, `Anthropic`, `OpenRouter` (PKCE sign-in or API key), `DeepSeek`, `xAI`, `Groq`, `Mistral`, local `Ollama`, and `Custom`.
- **5 Translation Engines + Smart Language Strip:** One-tap switching across `Google Direct` (with short-word `sl=auto` fix), `Apple / ML Kit On-Device`, `MyMemory`, `LibreTranslate`, and `AI Model`, plus a smart-ordered language strip and 22-language searchable picker.
- **Security & Verified Updates (`Ed25519 + SHA-256`):** Mandatory GitHub API SHA-256 digest + detached `.sig` Ed25519 verification on macOS/Windows, private-storage APK TOCTOU re-verification on Android, password/concealed clipboard & terminal `Ctrl+C` guards, strict anti-SSRF URL validation, and a documented [THREAT-MODEL.md](THREAT-MODEL.md).
- **Accessibility, WCAG Contrast & Fluid Motion:** WCAG-AA Light-mode & luminance-aware accent contrast, VoiceOver/TalkBack/WAI-ARIA keyboard navigation & labels, and critically damped motion that respects `Reduce Motion` across every surface.
- **Lightweight Native Android App (~8.5 MB):** Built in **Kotlin + Jetpack Compose** with `ACTION_PROCESS_TEXT`, Quick Settings Tile, image sharing, Play Services dynamic OCR, offline ML Kit packs, and ABI-aware in-app updates.
- **Full Writing Suite & Smart Converters:** Grammar fix, paraphrase/rewrite, 11 tones, summarize, explain, smart reply, custom prompts, direct text replace, read aloud, OCR, System Dictionary, Wikipedia, offline HEX/currency/unit/math/JSON detection, custom glossaries (`CSV/TSV/JSON`), and `.auraext` extensions.

#### Quick Shortcuts & Access
| Action | macOS | Windows | Android |
| :--- | :---: | :---: | :---: |
| Quick Panel | `⌥ Space` | `Ctrl + Shift + Space` | App icon / Quick Tile |
| Capture & Translate Paragraph | Drag Bubble / Auto-Select | Drag Bubble / `Alt + Shift + T` | Drag Bubble onto paragraph / Process Text |
| Image OCR | `⌥ ⇧ S` | — | Share image / `OCR` button |

**License:** Open-source under the [MIT License](LICENSE).

</details>
</div>
