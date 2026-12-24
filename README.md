<div align="center">
  <img src="docs/logo.png" width="104" height="104" alt="شعار RitalAI" />
  <h1>RitalAI Translate</h1>
  <p><strong>مساعد ترجمة وكتابة ذكي فائق السرعة لأنظمة macOS و Windows و Android</strong></p>

  <p>
    <a href="https://github.com/Esl4mali/RitalAI/releases/latest"><img src="https://img.shields.io/badge/Download-Latest%20Release-22D3EE?style=for-the-badge&logo=github" alt="Download Latest Release" /></a>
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
| **macOS** (Apple و Intel) | [**RitalAI-1.2.2.dmg**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2.dmg) | اسحب التطبيق إلى مجلد التطبيقات، وعند أول تشغيل اضغط بزر الفأرة الأيمن ← **فتح**، ثم فعّل صلاحيتي إمكانية الوصول وتسجيل الشاشة. |
| **Windows 10 / 11** (مثبّت) | [**RitalAI_1.2.2_x64-setup.exe**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI_1.2.2_x64-setup.exe) | شغّل المثبّت واتبع الخطوات، وسيعمل البرنامج مباشرةً في شريط المهام مع اختصار `Ctrl + Shift + Space`. |
| **Windows 10 / 11** (MSI) | [**RitalAI_1.2.2_x64_en-US.msi**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI_1.2.2_x64_en-US.msi) | حزمة التثبيت القياسية لأجهزة ويندوز. |
| **Android 10+** (`arm64-v8a` ~8.5 MB) | [**RitalAI-1.2.2-arm64-v8a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2-arm64-v8a.apk) | لمعظم هواتف أندرويد الحديثة. فعّل **الظهور فوق التطبيقات** و**إمكانية الوصول** لتفعيل السحب والإفلات الذكي للفقرة. |
| **Android 10+** (`armeabi-v7a` ~7.8 MB) | [**RitalAI-1.2.2-armeabi-v7a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2-armeabi-v7a.apk) | للأجهزة الأقدم بمعمارية `32-bit`. |

> **ملاحظة:** الترجمة المجانية عبر **Google** و**MyMemory** و**ترجمة Apple المحلية** (macOS 15+) و**ML Kit المحلية** (Android) تعمل فوراً **دون الحاجة إلى مفتاح API**. الإصدارات السابقة: [v1.2.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.1) • [v1.2.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.0) • [v1.1.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.1.1) • [v1.0.4](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4) • [v1.0.3](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.3) • [v1.0.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.2) • [v1.0.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.1) • [v1.0.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.0).
>
> **تحديثات Android:** يُثبّت التحديث الجديد فوق الإصدار القديم مباشرةً مع الحفاظ على بياناتك دون حذف التطبيق؛ لذلك تُوقّع إصدارات CI بالمفتاح نفسه عبر الأسرار `ANDROID_KEYSTORE_BASE64` و`ANDROID_KEYSTORE_PASSWORD` و`ANDROID_KEY_ALIAS` و`ANDROID_KEY_PASSWORD`. الإصدارات القديمة التي وُقّعت بمفاتيح تجريبية مختلفة تحتاج إلى إعادة تثبيت يدوية مرة واحدة فقط.

---

## أبرز المزايا

- **أيقونة عائمة وسحب وإفلات ذكي للفقرة:** تلتصق بحافة الشاشة وتتحول عند السحب لمؤشر تصويب يبرز **الفقرة كاملةً** ويلتقطها تلقائياً عند الإفلات فوق النص (على macOS وWindows وAndroid عبر خدمة إمكانية الوصول الاختيارية).
- **شبكة خدمات أنيقة من 5 أعمدة + موشن سلس:** أيقونات خطية واضحة وعناوين مختصرة في البوب أب عند التحديد وقائمة «المزيد» واللوحة السريعة، مع حركة Spring ناعمة وانتقالات انسيابية بين التبويبات والثيمات.
- **5 محركات ترجمة + شريط لغات ذكي:** تبديل فوري بين `Google` و`Apple / ML Kit` (محلي دون إنترنت) و`MyMemory` و`LibreTranslate` وموديل الذكاء، مع **شريط لغات مرتّب ذكياً** يظهر أعلى الشبكة عند الترجمة وقائمة 22 لغة بالبحث والتثبيت.
- **10 مزودات ذكاء اصطناعي + اختبار الاتصال:** بشعاراتها ورابط مباشر لـ `Get API Key`، قائمة موديلات ذكية بالبحث واختيار تلقائي لأفضل موديل مجاني، و**زر اختبار الاتصال** مع عرض زمن الاستجابة (`ms`) وحفظ وتعديل وحذف الموديلات المحفوظة على **جميع المنصات**.
- **تطبيق Android أصلي فائق الخفة (~8.5 MB):** مبني بـ **Kotlin + Jetpack Compose** مع دعم قائمة تحديد النص (`ACTION_PROCESS_TEXT`)، مربع الإعدادات السريعة (`Quick Tile`)، مشاركة الصور والنصوص، قراءة الصور `OCR` عبر خدمات Google Play، وحزم ترجمة `ML Kit` دون إنترنت.
- **أدوات الكتابة الكاملة:** تصحيح، إعادة صياغة، 11 نبرة، تلخيص، شرح، رد ذكي، أوامر مخصّصة، استبدال مباشر للنص، قراءة صوتية، والتقاط الشاشة (`OCR`).
- **قواميس ومحولات ذكية:** قاموس النظام وويكيبيديا، وتحويل فوري دون إنترنت للألوان (`HEX`) والعملات والوحدات والمعادلات و`JSON`، وإضافات `.auraext` وقواميس `CSV/TSV/JSON`.
- **تحديث تلقائي داخل التطبيق:** تحقق وتنزيل وتثبيت التحديثات مباشرةً من GitHub لكل منصة (مع اختيار حزمة معمارية المعالج تلقائياً على أندرويد).
- **مظهر OLED Obsidian فاخر:** يشمل **الأبيض النقي** و**الأسود الفاحم** ومنتقي لون مخصّص و4 أنماط زجاجية مع دعم تلقائي لاتجاه العربية (`RTL`) والإنجليزية (`LTR`).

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
      <sub><b>مزودات الذكاء الـ 10 واختبار الاتصال وحفظ الموديل</b></sub>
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
A fast AI translation and writing assistant for **macOS**, **Windows**, and **Android**.

#### Direct Download
| Platform | Installer | Quick Install |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon & Intel) | [**RitalAI-1.2.2.dmg**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2.dmg) | Drag to `Applications`. First launch: right-click → **Open**, then grant Accessibility & Screen Recording permissions. |
| **Windows 10 / 11** (Setup) | [**RitalAI_1.2.2_x64-setup.exe**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI_1.2.2_x64-setup.exe) | Run the setup wizard; **RitalAI** stays in your system tray with `Ctrl + Shift + Space`. |
| **Windows 10 / 11** (MSI) | [**RitalAI_1.2.2_x64_en-US.msi**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI_1.2.2_x64_en-US.msi) | Standard Windows Installer package. |
| **Android 10+** (`arm64-v8a` ~8.5 MB) | [**RitalAI-1.2.2-arm64-v8a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2-arm64-v8a.apk) | Modern 64-bit phones. Grant **Overlay** & **Accessibility** for smart drag-to-select paragraphs. |
| **Android 10+** (`armeabi-v7a` ~7.8 MB) | [**RitalAI-1.2.2-armeabi-v7a.apk**](https://github.com/Esl4mali/RitalAI/releases/download/v1.2.2/RitalAI-1.2.2-armeabi-v7a.apk) | Older 32-bit ARM devices. |

> Free translation works immediately **with no API key required** via Google, MyMemory, Apple On-Device (macOS 15+), and ML Kit On-Device (Android). Previous releases: [v1.2.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.1) • [v1.2.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.2.0) • [v1.1.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.1.1) • [v1.0.4](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.4) • [v1.0.3](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.3) • [v1.0.2](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.2) • [v1.0.1](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.1) • [v1.0.0](https://github.com/Esl4mali/RitalAI/releases/tag/v1.0.0).
>
> **Android updates:** New APKs install directly over the old version while keeping your data — no need to uninstall. CI releases are signed with one stable key via the `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` secrets. Old builds signed with different ephemeral keys need a one-time manual reinstall.

#### Key Features
- **Edge-Peek Bubble & Smart Paragraph Capture:** Turns into a crosshair when dragged over text, highlights the paragraph, and captures/translates it automatically on drop across **macOS, Windows, and Android** (via opt-in Accessibility Service on Android).
- **5-Column Services Tile Grid & Smooth Motion:** Clean icons, crisp labels, spring animations, and fluid theme/tab transitions across selection popup, More Tools, and Quick Panel.
- **5 Translation Engines + Smart Language Strip:** One-tap switching across `Google Direct`, `Apple / ML Kit On-Device`, `MyMemory`, `LibreTranslate`, and `AI Model`, with a smart-ordered language pill strip and 22-language searchable picker.
- **10 AI Providers (BYOK) + Connection Testing:** Brand logos, `Get API Key` links, searchable model picker (leave blank to auto-pick the best free model), live **Test Connection** with latency (`ms`), and saved model profile CRUD on every platform.
- **Lightweight Native Android App (~8.5 MB):** Built in **Kotlin + Jetpack Compose** with `ACTION_PROCESS_TEXT`, Quick Settings Tile, image sharing, Play Services dynamic OCR, offline ML Kit packs, and ABI-aware in-app updates.
- **Full Writing Suite & Smart Converters:** Grammar fix, rewrite, 11 tones, summarize, explain, smart reply, custom prompts, direct text replace, read aloud, OCR, System Dictionary, Wikipedia, offline HEX/currency/unit/math/JSON detection, custom glossaries (`CSV/TSV/JSON`), and `.auraext` extensions.
- **OLED Obsidian Luxury UI:** Pure White, Pure Black, custom color picker, 4 glass styles, and automatic `RTL`/`LTR` direction.

#### Quick Shortcuts & Access
| Action | macOS | Windows | Android |
| :--- | :---: | :---: | :---: |
| Quick Panel | `⌥ Space` | `Ctrl + Shift + Space` | App icon / Quick Tile |
| Capture & Translate Paragraph | Drag Bubble / Auto-Select | Drag Bubble / `Alt + Shift + T` | Drag Bubble onto paragraph / Process Text |
| Image OCR | `⌥ ⇧ S` | — | Share image / `OCR` button |

**License:** Open-source under the [MIT License](LICENSE).

</details>
</div>
