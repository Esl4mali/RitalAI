# Changelog — سجل التحديثات

## [2.5.0] — 2027-01-02

### استقرار: منطق واحد للمنصات الثلاث / Stability: one logic for all three platforms
- صار المحوّل الذكي وقراءة الردود والأخطاء وقائمة النماذج والتبديل بين النماذج المجانية ونصوص التعليمات في نواة واحدة مشتركة، فتتصرف المنصات بالطريقة نفسها.
- ويندوز: يفهم المحوّل `8÷2` و`10-5-2` و`1,000+5` و`100usd` و`100° F`، ولا يقرأ `$1,00` على أنها 100، وتظهر نتيجة الحساب وحدها، ونصوص التعليمات صارت مثل أندرويد.
- النماذج المجانية: تغيّرت قواعد الانتقال للنموذج التالي ورسائل الفشل، ونموذج تالف في القائمة يُتخطّى ولا يُلغي القائمة كلها.
- الأمان: ترفض المنصات الثلاث عناوين الميتاداتا وعناوين `*.internal` للخوادم.
- The converter, reply and error parsing, model catalogue, free-model fallback and prompts now live in one shared core, so the three apps behave the same.
- Windows: the converter reads `8÷2`, `10-5-2`, `1,000+5`, `100usd` and `100° F`, no longer reads `$1,00` as 100, shows a sum's result alone, and uses Android's prompt wording.
- Free models: the rules for moving to the next one and the failure messages changed; a broken catalogue entry is skipped instead of rejecting the list.
- Security: all three platforms refuse cloud metadata and `*.internal` server addresses.

## [2.4.0] — 2026-12-31

### لقطة الشاشة / Screenshot (macOS, Windows)
- `⌥⇧S` على الماك و`Alt+Shift+O` على ويندوز: تلتقط بأداة النظام، وتفتح الصورة داخل RitalAI لتحديد نصها ونسخه وترجمته، ونسخ الصورة أو حفظها أو سؤال الذكاء عنها.
- على الماك حلّت محل «التحديد بالدائرة»، وعلى ويندوز تفتح الصورة بدل صفحة المحادثة مباشرة. تحديد النص من فوق الصورة على الماك يحتاج جهازًا يدعم Live Text، وزر «نسخ النص» يعمل بدونه.
- `⌥⇧S` on Mac and `Alt+Shift+O` on Windows: the system's own tool takes the picture, and it opens inside RitalAI to select, copy and translate its text, copy or save the picture, or ask AI about it.
- It replaces Circle to Search on Mac, and on Windows the picture opens instead of the chat page. Selecting text on the picture needs a Mac with Live Text; the Copy Text button works without it.

### الحركة / Motion (macOS, Windows)
- القوائم والصفحات تتحوّل من واحدة إلى الأخرى بسلاسة، والبطاقة تتمدد إلى مقاس الجديدة. ومع «تقليل الحركة» في النظام تبقى الحركة بسيطة.
- Menus and pages melt from one into the next while the card grows to its new size. With Reduce Motion on, it stays simple.

## [2.3.0] — 2026-12-31

### ترجمة الشاشة / Screen translation (Windows)
- `Alt+Shift+S` (أو من الرئيسية أو أيقونة شريط المهام): حدّد جزءًا أو انقر لترجمة الشاشة كلها، فتظهر الترجمة مكان النص الأصلي وبألوانه. الصورة لا تغادر الجهاز؛ النص فقط يُرسل إلى محرك الترجمة. ومع محرك «نموذج الذكاء الاصطناعي» يُستخدم محرك آخر مفعّل، واسمه ظاهر في الشريط.
- `Alt+Shift+S` (or from Home or the tray icon): pick a part or click for the whole screen, and the translation appears over the original in its own colors. The picture never leaves the computer; only the text goes to the translation engine. With the "AI model" engine, another enabled engine is used, and the bar names it.

### اللغات / Languages (Windows)
- 222 لغة بدل 21، وأي لغة أخرى بكتابة رمزها في البحث. LibreTranslate وMyMemory لا يدعمان كل اللغات.
- 222 languages instead of 21, and any other one by typing its code in the search. LibreTranslate and MyMemory do not support all of them.

## [2.2.0] — 2026-12-30

### الردود والمخرجات / Replies and output
- الرد لا تظهر فيه كلمات مثل `**Label**` و`**Reply**`، ولا يبدأ بمنشن، والإجابات بدون علامات Markdown، والرابط يظهر كنص وعنوانه بين قوسين.
- Replies never show `**Label**` or `**Reply**` or start with a mention, and answers come without Markdown marks; a link shows as its text with the address in brackets.

### الموديلات المجانية / Free models
- الوضع المجاني يبدأ الآن بموديل `Particle 1`، الأفضل عربيةً والأسرع بين ما اختبرناه، ثم `Beam` ثم `Nemotron Nano` ثم `openrouter/free`. الموديل الأول السابق كان يرد بخطأ 404، و`Solar Mini` كانت عربيته ضعيفة.
- الافتراضي في Gemini أصبح `gemini-3.8-flash`، وفي Groq `gpt-oss-120b`، وكلاهما له حد مجاني. وأضيفت موديلات مجانية إلى اقتراحات OpenRouter.
- The free mode now starts with `Particle 1`, the best at Arabic and the fastest we tested, then `Beam`, `Nemotron Nano` and `openrouter/free`. The previous first model answered with a 404, and `Solar Mini` was weak in Arabic.
- The default is now `gemini-3.8-flash` on Gemini and `gpt-oss-120b` on Groq, both with a free tier. Free models were added to the OpenRouter suggestions.

### القائمة / Menu
- «تحسين» يجمع: تصحيح، صياغة، أقصر، أطول، النبرة. و«شرح» يجمع: شرح، تلخيص، نقاط. و«بحث» يجمع: القاموس، ويكيبيديا، Google. و«لصق» داخل «تعديل».
- من ثبّت «تلخيص» أو «تصحيح» في القائمة يجد مكانه «شرح» أو «تحسين».
- "Improve" holds Fix, Rewrite, Shorter, Longer and Tone; "Understand" holds Explain, Summary and Bullets; "Search" holds the dictionary, Wikipedia and Google; "Paste" is inside "Edit".
- A pinned "Summarize" or "Fix" becomes "Understand" or "Improve".

### إصلاحات / Fixes
- **Windows:** القائمة المختصرة كانت أحيانًا تعرض الإعدادات الافتراضية بعد تشغيل البرنامج، إلى أن يتغير أي إعداد.
- **Windows:** the short menu sometimes used the default settings after the app started, until a setting changed.
- الأداة التي تحتاج نصًا تطلبه الآن، بدل أن تفتح بطاقة فارغة عندما لا يصل النص المحدد.
- A tool that needs text now asks for it instead of opening an empty card when no selection arrived.

### تخصيص الأدوات / Tool settings
- كل الأدوات في قائمة واحدة داخل «القائمة والأدوات»: مكانها (القائمة أو «المزيد» أو مخفية)، وترتيبها، واسمها، وتعليماتها، والخيارات التي بداخلها.
- أدواتك الخاصة يمكن الآن تعديلها ووضعها في القائمة نفسها. وزر واحد يعيد الأدوات إلى وضعها الأصلي دون حذف أدواتك.
- **Android وmacOS:** الأداة المقفولة من الإعدادات كانت تبقى ظاهرة في القائمة المختصرة.

- Every tool is in one list under "Menu and tools": its place (menu, More or hidden), order, name, instruction and the choices inside it.
- Your own tools can now be edited and placed in the menu itself. One button brings the tools back to the original without deleting yours.
- **Android and macOS:** a tool turned off in Settings still showed in the short menu.

## [2.1.0] — 2026-12-30

### الصفحة الرئيسية / Home
- خانة كتابة واحدة كبيرة، وتحتها اللغة ومحرك الترجمة وخيارات القائمة المختصرة كلها، على Windows وmacOS وAndroid. `Ctrl+Enter` أو `⌘+Return` يترجم.
- النص الذي تكتبه لا يضيع عند زيارة الإعدادات أو السجل، ولا عند إغلاق النافذة على الكمبيوتر.

- One large text field with the language, the translation engine and every short-menu tool under it, on Windows, macOS and Android. `Ctrl+Enter` or `⌘+Return` translates.
- What you typed survives a visit to settings or history, and closing the window on a computer.

### التحديثات / Updates
- عند صدور إصدار جديد تظهر بطاقة في الرئيسية: «حدّث الآن» أو «ليس الآن». التحديث غير إجباري، وتبقى أيقونة صغيرة أعلى الصفحة وخيار في الإعدادات.
- A new version is offered on the home page: Update now or Not now. It is never required; a small header icon and Settings keep offering it.

### الأيقونة والقائمة / Icon and menu
- **Windows وmacOS:** دبل كليك على الأيقونة يفتح البرنامج، والكليك اليمين يفتح قائمة فيها «فتح البرنامج» و«القائمة الرئيسية». أُلغي الضغط المطوّل.
- «تحسين» مقفول افتراضيًا ومكانه في «المزيد»، ويمكن إظهاره من الإعدادات.
- «فهم» صار «شرح»، و«صياغة بديلة» دُمجت في «إعادة صياغة»، والنصوص بعربية بيضاء.
- **Android:** أزرار «ترجمة» و«نسخ» و«القائمة» تحت النص المحدد، مقفولة افتراضيًا (تُشغَّل من الإعدادات، وتحتاج إمكانية الوصول).

- **Windows and macOS:** double click on the icon opens the app, and right click shows "Open RitalAI" and "Main Menu". The long press is gone.
- "Improve" is off by default and lives under "More"; turn it on in Settings.
- Clearer names, and "Paraphrase" merged into "Rewrite".
- **Android:** "Translate", "Copy" and "Menu" buttons under selected text, off by default (turn on in Settings; needs the accessibility service).

### إصلاحات / Fixes
- **Windows:** الروابط الخارجية (صفحة الإصدار والبحث وصفحات المفاتيح) كانت لا تفتح.
- **Windows:** فتح البرنامج وهو يعمل يُظهر نافذته، بدل تشغيل نسخة ثانية بأيقونة ثانية.
- **macOS:** أول نافذة بعد التشغيل كانت تظهر صغيرة جدًا، والبرنامج يفتح على الرئيسية حتى بدون مفتاح.
- **Android:** صورة قديمة كانت قد تُرسل مع سؤال جديد دون أن تظهر.

- **Windows:** external links (release page, web search, key pages) did not open.
- **Windows:** opening the app while it runs shows its window instead of starting a second copy with a second icon.
- **macOS:** the first window after launch could be tiny, and the app now opens on home without a key too.
- **Android:** an earlier picture could be sent along with a new question without being shown.

## [2.0.2] — 2026-12-29

### تحليل الصورة بالذكاء على Windows / Image analysis on Windows
- **Windows:** زر «تحليل الصورة بالذكاء» بعد اختيار صورة أو لصقها أو قص جزء من الشاشة. تُرسل الصورة إلى المزود الذي اخترته عند الضغط على الزر فقط، ويحتاج مزودًا يقبل الصور لأن المصدر المجاني للنصوص فقط.
- **Windows:** التلميح العربي داخل الحقول الفارغة لم يعد مقصوصًا أو معكوس الترتيب.
- **تنظيف:** حذف كود لم يعد مستخدمًا على المنصات الثلاث.
- **README:** صور جديدة من الإصدار الحالي على macOS وWindows وAndroid.

- **Windows:** an "Analyze Image (AI)" button after picking or pasting an image, or snipping the screen. The image is sent to the provider you chose only when you press it. It needs a provider that accepts images; the free source is text only.
- **Windows:** Arabic hints in empty fields are no longer cut or shown in the wrong order.
- **Cleanup:** removed code that was no longer used on the three platforms.
- **README:** new pictures of the current version on macOS, Windows and Android.

## [2.0.1] — 2026-12-29

### نسخ أسرع وقراءة النص من الصور على Windows / Faster copy, and text from images on Windows
- **القائمة:** زر «نسخ» للنص المحدد بجوار «ترجمة» مباشرة على Android وWindows وmacOS.
- **Windows، الأيقونة العائمة:** تلتصق بحافة الشاشة، وتعود دائمًا بعد الترجمة أو أي قائمة. كانت القوائم المفتوحة من تحديد نص أو من اختصار تخفيها دون رجوع.
- **Windows، قراءة النص من الصور (OCR):** زر «OCR» في صفحة المحادثة، ولصق صورة بـ`Ctrl+V`. القراءة محلية بمحرك Windows، ولا تُرسل الصورة إلى أي خدمة. العربية تحتاج إضافة اللغة العربية في إعدادات Windows.
- **Windows، الاختصارات:** `Alt+Shift+O` يقص جزءًا من الشاشة ويقرأ نصه. كل الاختصارات أصبحت تُسجَّل بضغط المفاتيح التي تريدها، ويمكن إيقافها.

- **Menu:** a "Copy" tile for the selected text right next to "Translate" on Android, Windows and macOS.
- **Windows, floating icon:** it sits on the screen edge and always returns after a translation or any menu. Menus opened from a selection or a shortcut used to hide it for good.
- **Windows, text from images (OCR):** an "OCR" button on the chat page, and pasting an image with `Ctrl+V`. Windows reads it on your computer; the image is not sent anywhere. Arabic needs the Arabic language added in Windows Settings.
- **Windows, shortcuts:** `Alt+Shift+O` snips a part of the screen and reads its text. Every shortcut is now set by pressing the keys you want, and can be turned off.

## [2.0.0] — 2026-12-29

### تصميم جديد موحّد على Android وWindows وmacOS / One new design on Android, Windows and macOS
- **الأيقونة والشريط:** الضغط على الأيقونة العائمة يفتح شريط «اسأل أو اكتب» الذي يخرج من مكان الأيقونة وبحجمها ويرجع إليها عند الإغلاق، مع احترام إعداد تقليل الحركة.
- **القائمة:** سحب الأيقونة فوق فقرة يفتح قائمة صغيرة: ترجمة وتحسين وفهم ورد وسؤال، وتختار أنت ما يظهر فيها. الترجمة التلقائية تنتقل بين لغتين تحددهما.
- **الشاشة الرئيسية:** حالة الخدمة وبطاقة لكل أداة. صفحة المحادثة ترتب الأدوات حسب النص واستخدامك.
- **السجل:** بحث ونسخ وحذف لكل عنصر على المنصات الثلاث، وحفظ النص المدخل كاملًا حتى 10 آلاف حرف و200 عنصر على Windows وmacOS.
- **الإعدادات:** صفحة لكل موضوع، ولون للأيقونة وحجم وشفافية وسرعة حركة.
- **الإملاء:** زر «اتكلم» في حقول الكتابة والبحث.
- **الموديل المجاني:** اختيار موديل مجاني بعينه أو ترك التبديل تلقائيًا.
- **الترقية:** الإعدادات ومفاتيح API محفوظة عند الترقية من 1.4.5. إعداد «شفافية الأيقونة وقت الخمول» حلّت محله شفافية واحدة للأيقونة والنوافذ.

- **Icon and bar:** tapping the floating icon opens the "ask or write" bar, which grows out of the icon and folds back into it. Reduce Motion is respected.
- **Menu:** dragging the icon over a paragraph opens a small menu whose tiles you choose. Auto translate switches between two languages you set.
- **Home and chat:** service status, one card per tool, and tools ranked by the text and by your use.
- **History:** search, copy and delete on all three platforms. Windows and macOS keep the entered text up to 10,000 characters, and 200 items.
- **Settings:** one page per subject, with icon color, size, opacity and motion speed.
- **Dictation:** a mic in the text and search fields.
- **Free model:** pin one free model or let the app switch by itself.
- **Upgrade:** settings and API keys carry over from 1.4.5. One opacity setting for the icon and its popups replaces "idle icon opacity".

## [1.4.5] — 2026-12-28

### أيقونات التطبيق بالشعار الجديد (macOS وWindows وAndroid)
- **الأيقونات:** أيقونة المشغّل ومربع الإعدادات السريعة على Android، وأيقونة التطبيق وشريط القوائم على macOS، وأيقونات Windows أصبحت بشعار فقاعة `R` من `docs/logo.svg`.
- **Android:** دعم الأيقونات المتأثرة بالثيم (Android 13).
- **Windows:** طبقة 32px أولًا في `icon.ico` لوضوح أيقونة النافذة وشريط المهام.
- **البناء:** `scripts/generate_icons.py` يولّد الأيقونات النقطية لـ macOS وWindows من ملف SVG نفسه.

## [1.4.4] — 2026-12-28

### شعار `R` بفقاعة الكلام وإعدادات أكثر تراصًا (macOS وWindows وAndroid)
- **الشعار:** حرف **`R` على هيئة فقاعة كلام** داخله 3 نجوم AI (`docs/logo.svg`) بلون الثيم، على خلفية بيضاء في الوضع الفاتح وسوداء في الداكن.
- **التباين:** ثيما «الأسود» و«الأبيض» النقيّان يبقى الشعار (وحدّ فقاعة Android) فيهما واضحًا على الخلفية المماثلة.
- **Windows:** إعداد جديد لـ**حجم النافذة المنبثقة**.
- **الإعدادات:** مسافات أكثر تراصًا.
- **macOS:** الفقاعة تدخل وضع السكون أيضًا بعد الإظهار/التشغيل وبعد إلغاء السحب.
- **النشر:** الإصدار يفشل عند غياب توقيع Ed25519 أو عدم تطابق أرقام النسخة أو الوسم، وإصلاح `scripts/release.sh` عندما تكون النسخة محدَّثة مسبقًا.

## [1.4.3] — 2026-12-28

### شعار `R` المطوي المتغيّر مع لون الثيم (macOS وWindows وAndroid)
- اعتماد النسخة النظيفة من شعار **`R` المطوي بأسلوب نتفلكس** (`docs/logo.png`).
- تحويل الشعار التفاعلي داخل التطبيق على المنصات الثلاث (`RitalLogoMark`، `RitalLogo.tsx`، `RitalLogo.kt`، و`RitalBubbleOrbView`) إلى **5 مسارات Vector نقية** تأخذ `accentColor` مع طبقات ظل/إضاءة شفافة (`black` و`white`) بحيث يتغيّر لون الشعار تلقائيًا مع تغيير ثيم التطبيق.

## [1.4.2] — 2026-12-28

### شعار D1 الجديد وتحوّل الحاوية الواحدة ووضع السكون (macOS وWindows وAndroid)
- **الشعار الجديد (`D1 — Mobius Fold R`):** تصميم هندسي نقي بفتحة داخلية `evenodd` وفاصل سلبي قطري `6.5u` بدون أي زحمة، موحّد على `RitalLogoMark` (macOS)، `RitalLogo.tsx` (Windows)، و`RitalLogo.kt` + `FloatingBubbleService.kt` (Android).
- **تحوّل الحاوية الواحدة السلس (macOS وWindows):**
  - macOS: دمج الكرة والشريط في حاوية واحدة متصلة (`spring(duration: 0.34, bounce: 0.08)` فتح / `easeIn(0.20)` إغلاق) مع إظهار متأخر للمحتوى (`0.10s`) وإزالة التبديل الحاد بين شجرتي العرض.
  - Windows: فصل توسّع الهيكل الخارجي عن ظهور المحتوى (`60ms` delay مع انزلاق `4px`) مع بقاء مصافحة `popup_painted`/`popup_closed` واختصارات لوحة المفاتيح.
- **وضع السكون الذكي `30px` (macOS وWindows، مطابق لـ Android):** انكماش الفقاعة بعد `2.2s` من الخمول إلى كرة مصغّرة `30px` ملاصقة للحافة بشفافية هادئة مع بقاء شعار D1 واضحًا، وعودة فورية سلسة (`170ms`) عند التمرير أو السحب أو النقر.

## [1.4.1] — 2026-12-27

### إصلاحات البناء والترجمة والأمان / Build, translation & safety fixes
- **النشر:** الإصدار يبقى مسودة حتى ينجح بناء المنصات الثلاث، وإصلاح فشل بناء Windows وAndroid في v1.4.0.
- **Android:** كشف أدق للغة (الإنجليزي القصير والنص المختلط)، منع ضياع السجل عند تجاوز 4MB، تصغير صور OCR، وإيقاف محرك القراءة عند الخمول.
- **Windows:** MyMemory يستخدم الكشف التلقائي للنص غير المؤكد، ورفض «استبدال» لم يعد صامتاً.
- **macOS:** عدم قراءة كلمات المرور من الحافظة، مهلة أطول وخطأ واضح لترجمة Apple، ونسخ الناتج عند تعذّر الاستبدال.

## [1.4.0] — 2026-12-28

### نظام Morph Motion الموحّد وتجديد UI/UX وإصلاحات P0/P1 (المنصات الثلاث) / Unified Morph Motion System, UI/UX Upgrade & P0/P1 Fixes
- **macOS (`ce58d05`, `d49081f`):**
  - فتح فوري للفقاعة بقراءة AX فقط دون تجميد `240ms` أو `Cmd+C` وهمي، وتوسيع منطقة لمس الفقاعة وإلغاء السحب العالق وإضافة لمسات Haptics.
  - إضافة `ProtectedAppsPolicy` لحماية برامج الرندر والطرفيات، وتفعيل المحوّل الذكي تلقائياً بتنسيق الآلاف و`inlineChipPreview`.
  - إصلاح اتجاه العربية `RTL` وتصدير `radial-menu.png`، وفصل بحث الموديل عن `activeModel`، وكشف تعارض الاختصارات الحي، وتباين `HoverHighlight`.
  - نظام `AuraMotion` الموحد بمساحة ظل شفافة `18pt` و`matchedGeometryEffect` و`Reduce Motion` كامل، وشبكة `4×3`، واختصارات `1–4` و`⌘C` و`⌘↵` و`⌘E`، ونافذة إعدادات قابلة للتحجيم (`720×540+`).
- **Windows (`1f2b689`):**
  - منع المناطق الميتة للنوافذ المخفية عبر `IsWindowVisible`، وإصلاح `quick_panel_hotkey`، وإظهار `paraphrase` مع هجرة الإعدادات.
  - استبدال `animate_popup_growth` بـ Single-Shot HWND ومصافحة الفريم (`popup_painted` / `popup_closed` / `quick_painted`)، مع **Win32 DWM Acrylic/Mica** حقيقي عبر `dwmapi`.
  - إصلاح `WH_KEYBOARD_LL` للتنقل بالكيبورد، وعامل UIA STA منفصل، وحماية الحافظة/اللصق وقائمة التطبيقات الموسّعة، وتحجيم DPI، وإصلاح تسريب `StreamRegistry`.
  - نظام حركة `motion.ts`، متغيرات Light/Dark الدلالية، تباين WCAG AA، `PopupWindow` بـ GPU morph وشريحة Smart Preview وزر المحرك النشط، و`QuickPanelWindow` بشبكة `4×3` و`SettingsWindow` بـ `layoutId` وشبكة `3×3` و`sr-only`.
- **Android (`4d80009`):**
  - ترقية Compose BOM إلى `2025.06.00` (Compose `1.8.2`)، وإضافة `SharedTransitionLayout` و`PredictiveBackHandler` حي وتحديث `enableOnBackInvokedCallback="true"`.
  - إصلاح حشو الكيبورد المزدوج في `MainActivity`، وتحويل `LocalRitalColors` إلى `compositionLocalOf`، وتفعيل زجاج API 31+ (`setBackgroundBlurRadius`) وMaterial You (`useDynamicColor`) وHaptics.
  - شاشة تابلت ثنائية اللوحة (`>= 840.dp`)، `SnackbarHost` مع Undo، تنزيل حزمة ML Kit مباشرة من بطاقة الخطأ، إصلاح إلغاء الكوروتينات و`goAsync()`، وتحسين تباين WCAG AA وTalkBack وRTL.

## [1.3.1] — 2026-12-27

### تحوّل الأيقونة السلس وسياسة التحديد الذكية وحماية برامج الرندر / Smooth Bubble Morph, Meaningful Selection & Render-App Safety
- **تحوّل الأيقونة إلى الشريط بحركة ظاهرة (macOS وWindows وAndroid):**
  - macOS: تثبيت الحالة المدمجة إطاراً واحداً قبل توسيع الشريط (`CATransaction.flush`) وإزالة تلاشي المحتوى، مع بقاء الأيقونة ظاهرة أثناء التحوّل واستعادتها عند الإغلاق.
  - Windows: إظهار نافذة البوب أب أولاً فوق مستطيل الأيقونة ثم تكبير حجمها ونقلها بإطار سلس (~280ms) مع حدث `rital://popup-shown` لبدء حركة CSS بعد ظهور النافذة فعلياً، ومنع سباق القياس أثناء الحركة.
  - Android: تحسين انطواء الأيقونة وإرجاعها بحركة مرنة، وإخفاء الأيقونة أثناء فتح البوب أب وإعادتها بعد الإغلاق.
- **البوب أب لا يظهر للأرقام والحروف المفردة والرموز (المنصات الثلاث):** سياسة موحّدة تشترط حرفين على الأقل وطولاً من 2 إلى 4000 حرف مع اختبارات وحدة على macOS وWindows وAndroid.
- **إصلاح ظهور «كاميرات» في برامج الرندر (Windows):** منع إرسال `Ctrl+C` والنقر الثلاثي و`Ctrl+V` الاصطناعية في برامج الرندر/المحركات (Blender وAfter Effects وUnreal وغيرها) وعندما لا يكون العنصر المركّز حقل نص حقيقي، مع التحقق من نوع العنصر عند نقطة الإفلات ومن أن نافذة الاستبدال ليست برنامج رندر.
- **بقاء الأيقونة ظاهرة عند الخمول (macOS وWindows):** إزالة الانطواء إلى مقبض نحيف ومنطقة الاستشعار المصغّرة؛ وعلى Android يبقى الانطواء كرة مصغّرة (30dp) تحتفظ بالشعار ولا تختفي.

## [1.3.0] — 2026-12-27

### الأمان والاستقرار والذكاء المجاني والموشن / Security, Stability, Free AI Stack & 60/120Hz Motion
- **الأمان وسلامة التحديثات وسلسلة الإمداد (`Ed25519 + SHA-256` & `THREAT-MODEL.md`):**
  - إضافة التحقق المزدوج من توقيع `Ed25519` (`.sig`) وبصمة `SHA-256` في محدّث macOS (`CryptoKit`) وWindows (`ed25519-dalek`) مع أداة التوقيع `scripts/sign_release.mjs`، وإزالة استدعاء `powershell` من محدّث Windows واستبدال مثبّت MSI بـ `%SystemRoot%\System32\msiexec.exe`.
  - نقل ملفات تحديث Android في `ApkUpdater` إلى المجلد الخاص `filesDir/updates/` مع إعادة التحقق قبل التثبيت وتضييق `file_paths.xml` وإزالة السقوط الصامت لتوقيع Debug في `release`.
  - توثيق نموذج التهديد في `THREAT-MODEL.md`، وتثبيت إجراءات GitHub Actions ببصمات SHA-1 (40 خانة) وصلاحيات دنيا، وإضافة بوابات `check_models.mjs` و`npm test` و`cargo test --locked` في مسار الإصدار.
  - تشديد سياسة الروابط ضد التباس المحلّل و`SSRF` (`url_policy.rs` وmacOS/Android)، وعزل مفاتيح `Custom`/`Ollama` حسب عنوان الخادم، وتأمين `KeychainStore`/`SecureKeyStore` و`LoopbackCallbackServer` بمهلة 2 ثانية.
  - حماية حقول كلمات المرور والحافظة السرية (`AXSecureTextField` / `IsSecureEventInputEnabled` / `ConcealedType` / `CurrentIsPassword` / `isSensitiveNode`)، ومنع إرسال `Ctrl+C` فوق الطرفيات على Windows (`WindowsTerminal` وVS Code و`cmd`/`powershell`).
- **الاستقرار ودعم `RTL` ومعالجة تنبيهات `OSV` (المنصات الثلاث):**
  - Windows: ترقية `lru` من `0.12` إلى `0.19` (`RUSTSEC-2026-0002` / `RUSTSEC-2026-0253`)، وإزالة `chrono` (`RUSTSEC-2026-0543`) ببديل قياسي خفيف، وإتمام الهجرة من `tauri-plugin-shell` إلى `tauri-plugin-opener` عبر الطبقات الأربع، وتفكيك صلاحيات `capabilities/` لكل نافذة مع سياسة CSP صارمة.
  - إصلاح تمدد `PopupWindow` على Windows (`shrink-0` لمنع الانحصار عند `260px`) وإبطال `resumeToken` عند تغيير النص، وإصلاح ثبات الفقاعة العائمة في `RTL` على macOS وAndroid (`Gravity.LEFT` و`layoutDirection: .leftToRight`) وسباق الإغلاق والفتح المتزامن على macOS.
  - نقل فحوصات `AX`/`UIA` وعمليات `DataStore`/`SAF` إلى خيوط خلفية، وإصلاح ترجمة الكلمات القصيرة على `Google Direct`، ومحلل `CSV` وفق `RFC-4180`، ومحلل `Retry-After` (`RFC-7231` HTTP-date)، وإغلاق سباقات `StreamRegistry` و`hide_radial_internal`.
- **ترقية الذكاء المجاني وتوحيد العقد (`catalog/models.json` & `catalog/contract-fixtures.json`):**
  - ترقية قائمة `auto` المجانية إلى أسرع وأدق النماذج المجتازة للاختبار الحي: `nvidia/nemotron-3.5-super-vl:free` ثم `upstage/solar-mini-4-5-free` ثم `nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free` ثم `nvidia/nemotron-3.5-lightning:free` و`kilo-auto/free`، مع إضافة `nvidia/nemotron-3.5-super-vl:free` في `openrouter` وتوحيد مهلة الـ 7 ثوانٍ وتأخير الـ 90 ثانية في المنصات الثلاث.
  - فصل الوضع السريع (`isFastTask`) عن اللوحة الكاملة (`QuickPanel`) بحيث تعمل خدمات `Ask AI` و`Explain` و`Expand` و`Tone` و`Custom Prompts` و`Follow-up` بالوضع الإبداعي الكامل (`isFastTask = false`) مع بقاء أزرار البوب أب المدمج سريعة الاستجابة.
- **إتاحة الوصول وتباين `WCAG` وموشن `60/120Hz`:**
  - تحسين تباين الوضع الفاتح وتباين النص فوق الألوان المخصّصة وفق `WCAG-AA` مع متابعة تغيير ثيم النظام لحظياً، وإصلاح أخطاء التنقل بلوحة المفاتيح (`Tab`/`Enter`/`Space`) وإضافة تسميات وسمات `VoiceOver` و`TalkBack` و`WAI-ARIA` وأهداف لمس متوافقة (`>= 48dp` على Android و`>= 26px` على Windows) وحواف `displayCutout` الآمنة.
  - تجميع تدفق البث كل ~30ms في مخازن معزولة لتخفيف إعادة البناء عند `60/120Hz`، وتقليص منطقة الفقاعة الخاملة على Windows إلى `24×48px`، وإلغاء التخصيصات المتكررة داخل `RitalBubbleOrbView`، وضبط منحنيات Spring منضبطة تحترم `Reduce Motion` بالكامل على macOS وWindows وAndroid.

## [1.2.2] — 2026-12-24

### تحوّل الأيقونة ومقبض الحافة وتنظيف ويندوز وترجمة المخرجات / Bubble Morph, Idle Edge Handle & UX Polish
- **تحوّل الأيقونة إلى الشريط (macOS وWindows وAndroid):** إضافة `setSuppressedByPopup` بحارس أجيال على Android وإلغاء الهامش الزائد (`BubbleReach = PopupMargin`)، وتمدد وانطواء Spring ملاصق للحافة على المنصات الثلاث مع احترام تقليل الحركة.
- **مقبض حافة دقيق عند الخمول (المنصات الثلاث):** انكماش الأيقونة بعد ~2.2 ثانية من عدم الاستخدام إلى علامة نحيفة (`5×36–38px`) ملاصقة لحافة الشاشة مع بقاء منطقة استشعار مريحة، وعودتها للكرة الكاملة عند التمرير أو اللمس أو السحب.
- **تنظيف أيقونة ويندوز وإصلاح قصّ الظلال:** توسيع نافذة `bubble` إلى `96×96`، استبدال `drop-shadow` المزدوج بـ `box-shadow` ناعم ورسم `RitalLogo` بمقاس صحيح (`42px`, `scale: 1`, `geometricPrecision`)، وزيادة `SHADOW_PAD` إلى `28` (`MAX_WIDTH = 458`) لمنع قصّ الظل.
- **زر الدخول السريع للقائمة الكاملة (المنصات الثلاث):** إضافة أيقونة القائمة بجانب التثبيت والإغلاق في الشريط (في الحالة الفارغة والعادية) مع تمرير النص الحالي.
- **ترجمة المخرجات مباشرةً (المنصات الثلاث):** إظهار زر «ترجمة» بجوار «نسخ» بعد أي مخرج غير ترجمة لنقله وترجمته فوراً إلى اللغة المقابلة الذكية مع فتح صف اللغات.

## [1.2.1] — 2026-12-24

### تحوّل الأيقونة للشريط وتسريع الذكاء الاصطناعي وزر النسخ / Bubble Morph, Faster AI & Copy Action
- **تحوّل الأيقونة إلى الشريط (macOS & Windows):** إخفاء الأيقونة العائمة عند فتح الشريط من خلالها ومحاذاة الشريط بمحاذاة حافة الشاشة مع حركة انتقال ناعمة، وعودة الأيقونة عند الإغلاق، وتصغير الشريط الفارغ ودمج زري التثبيت والإغلاق في نفس السطر.
- **نسخ النص المحدّد مباشرةً (المنصات الثلاث):** إضافة زر «نسخ» بجوار «ترجمة» في صف الإجراءات مع علامة ✓ عند النسخ دون إغلاق الشريط.
- **تسريع خدمات الذكاء الاصطناعي المجانية وتقليل الأخطاء (`catalog/models.json` والمنصات الثلاث):**
  - تقديم الموديلات الأسرع غير المبطّأة بالتفكير (`upstage/solar-mini-4-5-free` ثم `nvidia/nemotron-3.5-lightning:free` و`nvidia/nemotron-3.5-super-vl:free` مع `reasoningEffort: "none"`)، وإزالة `particle-ai/particle-1:free` المعطّل بـ 429، ونقل `kilo-auto/free` كاحتياطي أخير.
  - ربط مهلة الـ 7 ثوانٍ في الوضع التلقائي بأول نص مرئي فعلي لا التفكير الصامت، وتخفيض ترتيب الموديلات المتعثرة مؤقتاً (`5xx`/مهلة/رد فارغ) لمدة 90 ثانية خلف الموديلات السليمة، وتفعيل الوضع السريع `isFastTask` لجميع خدمات البوب أب.
  - إرسال `reasoning_effort: "none"` تلقائياً لنماذج `nemotron` عبر OpenRouter في المهام السريعة.

## [1.2.0] — 2026-12-24

### الذكاء التلقائي والبوب أب الموحّد / Smart Models & Unified Compact Popup
- **البوب أب الموحّد على المنصات الثلاث (Android وmacOS وWindows):**
  - نافذة واحدة مدمجة بحجم المحتوى (سطر واحد: 3 خيارات ذكية + «المزيد» بحد عرض ~430px) تنفتح بجانب الأيقونة أو المؤشر وتنمو من حافة التثبيت دون قفز أو وميض.
  - لا يُرسل أي نص تلقائياً قبل اختيار المستخدم، مع خيار **«ترجمة فورية بعد سحب الأيقونة وإفلاتها»** (مغلق افتراضياً).
  - ترتيب ذكي (`SmartActionRanker`) حسب نوع النص وتعلّم محلي من الاستخدام قابل للمسح من الإعدادات.
  - تبديل اللغات والنبرات والمحركات في نفس السطر مع بحث داخل «⋯» فقط، وظهور النتيجة أسفل السطر مع «نسخ» و«استبدال» و«تكبير» و«⋯» لأدوات المتابعة والنطق.
  - معاينة سطر واحد قابلة للنقر للتعديل، وحالة فارغة مع «لصق» و«اسأل» (و`OCR` حيث يتاح)، ودعم RTL والثيم الفاتح وتقليل الحركة وقارئ الشاشة.
- **نظام الموديلات الموحّد والوضع التلقائي (`catalog/models.json`):**
  - كتالوج موديلات مشترك يُحدّث من GitHub وفحص تلقائي في CI، وإزالة الموديلات المتوقفة.
  - وضع **تلقائي (مجاني)** عبر Kilo مع بدائل فورية وطلب موافقة واضحة قبل إرسال أي نص.
  - **تسجيل دخول OpenRouter** من المتصفح (مع بديل إدخال الرمز يدوياً) بدل نسخ المفاتيح، واكتشاف تلقائي لمزوّد المفتاح عند لصقه.
  - اختبار اتصال سريع بمهلة 8 ثوانٍ ورسائل خطأ واضحة ومفصّلة.
- **إصلاحات عاجلة وأمان وموثوقية:**
  - Windows: صلاحية قراءة/كتابة الحافظة مع الحفاظ على التنسيق، حماية الطرفيات من `Ctrl+C` أثناء السحب، إصلاح التحديث التلقائي، منع ظهور نتيجة قديمة فوق نص جديد، وعرض أخطاء تعارض الاختصارات.
  - macOS: عدم سلب التركيز عند التحديد، عرض نتائج الأوامر المخصصة، رسائل صلاحية تسجيل الشاشة، وحماية الحافظة.
  - Android: إرسال مفاتيح `Custom`/`Ollama` للخادم الذي حُفظت له فقط، ثبات الأيقونة العائمة وزر الاستبدال، والحفاظ على النص عند تدوير الشاشة.

## [1.1.1] — 2026-12-23

### مراجعة شاملة وإصلاحات الأمان والاستقرار / Security, Stability & Update Review
- **التحديث المباشر فوق الإصدار القديم دون حذف (المنصات الثلاث):**
  - **Android:** توقيع ثابت لكل إصدارات CI عبر keystore من أسرار GitHub (`ANDROID_KEYSTORE_BASE64` وغيرها) مع رفض بناء APK بمفتاح Debug، واشتقاق `versionCode` تلقائياً من `VERSION` (`v1.1.1` ← `versionCode 10101`)، وتحقق `ApkUpdater` من مضيف GitHub عبر HTTPS وبصمة SHA-256 (من `digest` في GitHub API) و`versionCode` الأعلى وتطابق شهادة التوقيع، وحذف ملفات APK القديمة، وإشعار واضح عند رفض التحديث، وتنبيه نجاح التثبيت فوق الإصدار الحالي مع بقاء البيانات.
  - **macOS:** تثبيت التحديث في مكان التطبيق المثبّت فعلياً (بما في ذلك `~/Applications`) بدل افتراض `/Applications`، والتحقق من `codesign --verify --deep --strict` وهوية الحزمة `com.ritalai.macos` قبل استبدال التطبيق، وفرض تقييم Gatekeeper/التوثيق عندما يكون الإصدار المثبّت موثّقاً، مع بقاء النسخة الاحتياطية والاسترجاع عند الفشل وحصر التنزيل في روابط GitHub الرسمية عبر HTTPS.
  - **Windows:** قبول التحديث المباشر من مثبّت NSIS أو MSI (مع اعتماد MSI كبديل تلقائي)، والتحقق من Authenticode بمقارنة التوقيع بالتطبيق المثبّت (قبول الموقّع الصالح، ورفض غير الموقّع إذا كان المثبّت موقّعاً أو مختلف التوقيع)، وحد أقصى 200MB للتنزيل.
- **الأمان والموثوقية (Android):**
  - `network_security_config.xml` يمنع HTTP الصريح لجميع المضيفات البعيدة ويسمح به فقط للمضيفات المحلية (localhost/127.0.0.1/10.0.2.2)، وتقييد استخدام HTTP في `AIRequestBuilder` والترجمة المجانية بالمضيفات المحلية فقط.
  - `SecureKeyStore`: عدم حذف التخزين المشفر عند فشل مؤقت والرجوع إلى ذاكرة الجلسة فقط بدل كتابة مفاتيح نصية على القرص، مع ترحيل المفاتيح القديمة من التخزين النصي وحذفها.
  - `HistoryStore` و`GlossaryAndExtensionStore`: تحميل متزامن وقت التهيئة وحماية عمليات الكتابة بـ `Mutex` لمنع فقدان البيانات.
  - `ApkUpdater`: حصر التنزيل في `github.com/Esl4mali/RitalAI/releases/download/` و`BubbleQuickActivity` معزول (`exported=false`) وقصر الـ extras الحساسة على الأنشطة الداخلية، وحماية `RitalAccessibilityService` من استبدال الحقل كاملاً عند اختلاف النص الأصلي.
  - إلغاء طلبات OkHttp عند إلغاء الـ coroutine، وفحص حجب Gemini (`promptFeedback.blockReason` و`finishReason`) بدل التجاهل الصامت، وعدم تنزيل موديلات ML Kit تلقائياً بالصمت مع رسالة واضحة، ونوع MIME الفعلي للصور (JPEG)، واستثناءات النسخ الاحتياطي للسجل والقواميس والامتدادات.
- **الأمان والموثوقية (macOS):**
  - تخزين المفاتيح في Keychain أولاً مع تحذير للمستخدم عند الرجوع إلى ملف `0600`، وترحيل المفاتيح القديمة إلى Keychain ومسح الملف النصي.
  - رفض تحديثات DMG من نطاقات غير GitHub عبر HTTPS، وتضمين رابط LibreTranslate في مفتاح الكاش، وفحص حجب Gemini، والتحقق من ترخيص الخادم (HTTPS لغير localhost)، وتقسيم MyMemory حسب البايتات، وعدم إرسال طلب عند تطابق لغة المصدر والهدف.
- **الأمان والموثوقية (Windows):**
  - كشف لغة المصدر المحلي (ISO) وتوحيد `sameLanguage` وتقسيم MyMemory حسب البايتات مع `urlencoding::encode` لـ `langpair`، وفحص حجب Gemini في البث، وحصر LibreTranslate في HTTPS لغير localhost، وتضمين رابط الخادم في مفتاح الكاش.

## [1.1.0] — 2026-12-22

### Fixed, Hardened & Upgraded Across All 3 Platforms / إصلاحات وتحسينات شاملة على المنصات الثلاث
- **مشترك (macOS & Windows & Android):**
  - تصفية أجزاء التفكير `thought: true` في بث `Gemini 2.5` لمنع تسرب نصوص التفكير الداخلية.
  - إضافة حد أقصى لعمق `MathParser` لمنع انهيار `StackOverflowError` وتجاهل أرقام الهواتف والتواريخ والعملات غير الصالحة (`$NaN`).
  - تحسين `MyMemory` (قبول `responseStatus` كنص أو رقم، وتقسيم الفقرات الطويلة، وتفادي قلب لغة المصدر)، وإيقاف تفعيل `LibreTranslate` المعطّل افتراضياً (مع إبقائه متاحاً للخوادم الذاتية)، وإعادة تمرير خطأ الإلغاء في `Google Direct`.
  - تقييد الروابط الخارجية `.auraext` ونتائج القاموس ببروتوكولي `http`/`https` فقط، وإزالة تكرار `reqwest::Client`/`OkHttpClient`.
- **Android (`v1.1.0` / `versionCode 10100`):**
  - **إصلاح `org.json` `"null"`** عبر `optStringOrEmpty` في جميع محلّلات JSON والبث.
  - **إصلاح زر «استبدال» بالكامل:** فصل `ProcessTextActivity` (`standard` بدون `taskAffinity`) عن `BubbleQuickActivity` (`singleTask`) مع استبدال جزئي مؤجّل للفقرة عبر `RitalAccessibilityService`.
  - **السحب والإفلات والتحديد الحي:** إصلاح إزاحة `110px` تحت شريط الحالة/النوتش (`LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS` وطرح `getLocationOnScreen`)، وإبقاء الإبراز أسفل الفقاعة دائماً مع حركة انتقال سلسة وشريط معاينة نصي وتغيير لون المؤشر للأخضر عند الإمساك بنص مع اهتزاز خفيف، وفحص `ACTION_UP` خارج الخيط الرئيسي، وتحسين اجتياز شجرة `Chrome`/`WebView`/`Compose` والتعرف على الاسم المختصر للخدمة.
  - **الاستقرار والحجم والواجهة:** حماية `BootReceiver` و`FloatingBubbleService` على Android 15/16، وحل مضاعفة حشوة الكيبورد (`imePadding`) وشريط التنقل مع إخفاء الشريط السفلي تلقائياً عند الكتابة، وانتظار قراءة `DataStore` قبل الترجمة التلقائية، وتحديد أقصى ارتفاع للقائمة (`82%`) مع زر طي/توسيع الأدوات، وقواعد `R8` و`backup_rules` لـ `EncryptedSharedPreferences`، وتنبيه تثبيت التحديث الآمن من قيود BAL، وتوحيد `values/strings.xml` (EN) و`values-ar/strings.xml` (AR)، وإظهار/إخفاء مفتاح API، وإصلاح `MlKit` للصينية و`ReadAloudManager` للنصوص الطويلة.
- **macOS (`v1.1.0`):**
  - إزالة الربط الإلزامي بـ `Translation.framework` لدعم macOS 14 Sonoma بسلاسة، وتجاهل `SIGPIPE`، وحماية `AppleShortcutRunner` و`AppUpdaterManager` من تعليق `Pipe` وتسابق البيانات، وتنزيل التحديثات خارج `@MainActor`.
  - تحويل فحص التحديد الحي (`AX`) إلى خيط خلفي مع مهلة `0.25s` وإزالة جميع تحويلات `as!` غير الآمنة، وإصلاح التصاق `didDrag` ومزامنة `Cmd+V` مع الحافظة.
  - ضبط `RTL` في `DropIconDockView` وتحجيم البلاطات بشكل متناسق لجميع المقاسات (`75%–135%`) بدون قص، وإزالة التكرار في «المزيد» وتوصيل الأوامر المخصّصة والبحث البصري، وتحديث معاينة استوديو المظهر إلى شبكة 5×2، وإصلاح `.translationTask` وحلقة إعادة تشغيلها وحراس إلغاء البث وتجاهل الكاش عند إعادة التوليد، وحماية `KeychainStore` عند الحذف والكتابة الذرية `0600`.
- **Windows (`v1.1.0`):**
  - تشديد الأمان: التحقق الصارم من نطاق GitHub و`.exe`/`.msi` وتنزيل متدفق في `update.rs`، وتفعيل سياسة `CSP` في `tauri.conf.json`.
  - حماية الحافظة والطرفيات: القراءة المباشرة من `UI Automation` أولاً، وحظر `Ctrl+C` داخل تطبيقات الطرفية، وحماية الصور/الملفات في الحافظة بقفل وتتابع `GetClipboardSequenceNumber`، وتحرير مفاتيح `Shift`/`Alt` قبل الإرسال.
  - إصلاح `WH_MOUSE_LL`/`WH_KEYBOARD_LL` (تجاهل الأحداث المحقونة `LLMHF_INJECTED`/`LLKHF_INJECTED`، خيط معالجة وحيد بدون `thread::spawn`، و`GetMessageW > 0` وإلغاء الخطاف)، والتقاط الفقرة الفعلية عبر `RangeFromPoint + ExpandToEnclosingUnit(Paragraph)`، ودعم الشاشات المتعددة و`rcWork` وإعادة التقييد عند التحجيم، وإصلاح وميض `reg.exe`، وتحديد وضع الإدخال في `SmartLanguagePicker`.
  - إصلاحات الواجهة والبث: إصلاح حفظ سجل الذكاء، وزر الإيقاف، ومبدّل المحركات، واستخدام `plugin-clipboard-manager` للنسخ، وإصلاح `clients5` (`["مرحبا","en"]`)، وإصلاح توكن `StreamRegistry`، وتحديد الأبعاد الديناميكية بدون قص، وإصلاح سباق `onBlur` وتخزين الوضع التلقائي، وتصحيح دوران `.aura-border-glow` بـ `@property`، وتحسين تباين الوضع الفاتح.

## [1.0.4] — 2026-12-22

### Added & Improved / الإضافات والتحسينات
- **تطبيق Android أصلي فائق الخفة (~8.5 MB، Kotlin + Jetpack Compose):** أول إصدار رسمي على GitHub Releases بنسختي `arm64-v8a` و`armeabi-v7a` مع دعم `ACTION_PROCESS_TEXT`، و`Quick Settings Tile`، والفقاعة العائمة، و`ML Kit` المحلي دون إنترنت، و`OCR` عبر خدمات Google Play، والقواميس `CSV/TSV/JSON`، وإضافات `.auraext`، والتحديث المباشر داخل التطبيق.
- **التقاط ذكي للفقرة عند سحب وإفلات الفقاعة (Android):** تحوّل الفقاعة إلى مؤشر تصويب مع إبراز حي للفقرة تحت الإصبع (`HoverHighlightView`) عبر خدمة `RitalAccessibilityService` الاختيارية والتقاطها وترجمتها تلقائياً عند الإفلات، مع تنبيه توجيهي واضح إن لم تكن الصلاحية مفعّلة وإعداد لتشغيل/إيقاف الميزة.
- **اختبار الاتصال وحفظ وتعديل الموديلات (Android):** إضافة زر **اختبار الاتصال (`Test Connection`)** مع عرض زمن الاستجابة (`ms`) وبطاقة **حفظ الموديل** عند النجاح وتعديل الموديلات المحفوظة ونافذة بحث سلسة للموديلات (`ModelPickerSheet`) مطابقةً لنسخة macOS.
- **تحسينات الواجهة والموشن والسلاسة (Android):** انتقالات `AnimatedContent` سلسة بين الشاشات والتبويبات، تحريك ألوان الثيم (`animateColorAsState`)، ارتداد Spring على الأزرار والـ chips، التمرير التلقائي لشريط اللغات الذكي، تحريك سلس لالتصاق الفقاعة بالحافة (`ValueAnimator`)، حفظ حالة التبويب عند التدوير، وتحديث حالة الصلاحيات تلقائياً عند العودة من إعدادات النظام.
- **مراجعة شاملة وإصلاحات حرجة (macOS & Windows):**
  - **Windows:** إصلاح تلف أحرف UTF-8 العربية أثناء البث المتقطع (`SSE`)، وإصلاح تسريب `StreamRegistry`، ونقل مفتاح Gemini إلى ترويسة `x-goog-api-key` مع فحص حالة HTTP في جلب الموديلات، وتحسين `test_provider_connection` لموديلات التفكير، وتبديل Google Direct إلى `POST` ودعم الجمل المتعددة و`MyMemory`، وإضافة `#[serde(default)]` لمنع مسح الإعدادات، وإصلاح `CoUninitialize` وحفظ الموديل المكتوب يدوياً ومنع تسرب حالة النوافذ وإصلاح زر `Escape`، وفحص حالة HTTP في محدّث التطبيق.
  - **macOS:** تحديث مثبّت التطبيق (`AppUpdaterManager`) ليستخدم النسخ الاحتياطي الآمن والتحقق من HTTP، وإصلاح تعليق `Pipe` في `AppleShortcutRunner`، وتصحيح معرّف إعادة فتح الإعدادات (`com.ritalai.macos`)، وإصلاح سباق إلغاء البث في `QuickPanelController`، واحترام إخفاء الفقاعة عند إعادة التشغيل، وتحديث أبعاد تصدير اللقطات (`ScreenshotExporter`) لشبكة الخدمات ذات الـ 5 أعمدة.
- **تحديث الوصف ولقطات الشاشة:** إعادة توليد لقطات شاشة macOS الجديدة وتحديث `README.md` ليشمل منصات macOS وWindows وAndroid.

## [1.0.3] — 2026-12-22

### Changed & Fixed / التغييرات والإصلاحات
- **إعادة تصميم شبكة الخدمات (macOS & Windows):** استبدال القائمة المدارية القديمة وشريط الأزرار بشبكة أنيقة من 5 أعمدة بأيقونات خطية واضحة (مع أيقونة ألوان متعددة لنمط النبرة/مخصّص) وعناوين مختصرة مفهومة في **البوب أب عند التحديد** و**قائمة المزيد** و**اللوحة السريعة**.
- **حركة وموشن سلس (Spring Motion):** إضافة حركة دخول متتالية وتكبير لطيف عند التمرير والضغط مع احترام خيار تقليل الحركة (`Reduce Motion`).
- **توحيد اسم الحزمة إلى RitalAI:** توحيد مجلدات وأهداف Swift من `AuraAI` / `AuraAICore` / `AuraAITests` إلى `RitalAI` / `RitalAICore` / `RitalAITests` مع الحفاظ على التوافق الكامل مع مفاتيح الإعدادات والسجل القديمة.
- **إصلاحات البناء والاختبارات (CI):** تفعيل اختبارات `swift test` الفعلية بدون تجاهل الأخطاء، وتثبيت `npm ci` الصارم، وتخفيف خصائص `tokio` في نسخة Windows، وإصلاح اختبارات `AIRequestBuilderTests` و`GeometryMathTests`.

## [1.0.2] — 2026-12-21

### Fixed & Improved / الإصلاحات والتحسينات
- **بوكس نتائج ديناميكي بحد أقصى 7 أسطر (macOS & Windows):** يتمدّد مربع النتيجة تلقائياً حسب طول النص من سطر واحد حتى **7 أسطر كحد أقصى**، مع تمرير رأسي ناعم للنصوص الأطول واستدعاء فوري لإعادة التحجيم بعد اكتمال الترجمة.
- **إصلاح جذري للأيقونة العائمة والسحب والإفلات على Windows:**
  - التثبيت التلقائي على حافة الشاشة اليمنى أو اليسرى عند التشغيل وتغيير الإعدادات.
  - سحب وحركة سلسة 120Hz عبر نظام Win32 (`GetCursorPos` + `is_left_mouse_down`) مع تحوّل الأيقونة إلى مؤشر تصويب عند السحب فوق النصوص.
  - التقاط الفقرة كاملةً عبر `UI Automation` مع بديل `triple-click + Ctrl+C` آمن يحفظ محتوى الحافظة للمتصفحات وPDF.
- **تفعيل البوب أب التلقائي عند التحديد وإغلاقه الفوري على Windows:** خطافات `WH_MOUSE_LL` و`WH_KEYBOARD_LL` أصلية مع مسبار حافظة لمنع الفتح العشوائي، وإغلاق فوري عند أي نقرة خارج النافذة أو أي زر في الكيبورد (دون التأثير على حقول البحث).
- **اكتمال خيارات وإعدادات Windows وتحديث الاستقرار:** تغيير الاختصار الافتراضي إلى `Ctrl+Shift+Space` (تجنباً لتعارض `Alt+Space`)، منع إغلاق النوافذ من تدميرها، قوائم اختيار الاختصارات، إظهار/شفافية الأيقونة العائمة، استيراد/تصدير القواميس CSV/JSON، قائمة شريط مهام كاملة، وفتح الإعدادات تلقائياً عند أول تشغيل.

## [1.0.1] — 2026-12-20

### Added & Improved / الإضافات والتحسينات
- **تغيير لغة الترجمة بعد الترجمة + قائمة لغات ذكية (22 لغة):** زر تبديل لغة فوري بجانب مبدّل المحركات مع بحث حي باللغة العربية أو الإنجليزية أو الاسم الأصلي ورمز اللغة، ودعم **تثبيت/إلغاء تثبيت اللغات المقترحة**.
- **تخصيص الخدمات وترتيبها:** قسم كامل في الإعدادات لإعادة ترتيب الخدمات (أعلى/أسفل)، وتفعيل أو إيقاف أي خدمة، وتعديل اسمها وتعليماتها المخصّصة للذكاء الاصطناعي مع زر استعادة الافتراضي.
- **إغلاق أسرع وأسهل للبوب أب:** إغلاق فوري عند الضغط على أي زر في الكيبورد (دون التأثير على حقول الكتابة) أو عند النقر بالماوس في أي مكان خارج النافذة.
- **تحديث تلقائي داخل التطبيق من GitHub:** فحص تلقائي للإصدارات الجديدة مع مقارنة SemVer، وتنزيل وتثبيت مباشر على macOS (`.dmg`) وWindows (`.exe`) مع الإبقاء على `v1.0.0` كإصدار سابق.
- **التشغيل التلقائي مع بدء النظام:** خيار مباشر في الإعدادات وقائمة الشريط العلوي (`SMAppService` / `LaunchAgent` على macOS، وسجل Windows Startup على Windows).

## [1.0.0] — 2026-12-19

### Added / الإضافات
- **macOS Universal Native App (`arm64` + `x86_64`)**:
  - هوية **RitalAI** بشعار هندسي مسطّح (موجة الترتيل `~` + نجمة الذكاء الاصطناعي `✦`).
  - دائرة عائمة تلتصق بحافة الشاشة وتظهر بالكامل عند التمرير، مع السحب والإفلات لتحديد الفقرة كاملة أو استخدام التحديد اليدوي.
  - قائمة مدارية دائرية (Radial Orbit Menu) قابلة للتكبير والتصغير (`75%–135%`) تتحوّل بسلاسة إلى بطاقة النتائج أو قائمة «المزيد».
  - 5 محركات ترجمة (Google Direct، Apple On-Device، MyMemory، LibreTranslate، AI Model) مع تبديل فوري بنقرة واحدة وأيقونات ملونة.
  - 10 مزودات ذكاء اصطناعي بشعاراتها الأصلية، رابط `Get API Key ↗`، قائمة موديلات ذكية مع بحث مباشر واختيار تلقائي لأفضل موديل مجاني، وإدارة كاملة للموديلات المحفوظة (إضافة/استخدام/تعديل/حذف).
  - ثيمات OLED Obsidian فخمة تشمل **الأبيض النقي** و**الأسود النقي** و**منتقي لون مخصّص** مع معاينة تفاعلية مباشرة.
  - قواميس مدمجة وخارجية، ويكيبيديا، قراءة صوتية، محولات ذكية (ألوان HEX، عملات، وحدات، معادلات، JSON)، وإضافات `.auraext`.
- **Windows Edition (Tauri v2 — Rust + React + Tailwind + Framer Motion)**:
  - واجهة متعددة النوافذ مطابقة لجمالية macOS (`bubble`، `radial`، `quick`، `settings`).
  - خلفية Rust متكاملة لـ SSE streaming، والترجمة المجانية، والمحولات الذكية، والقواميس، وتكامل Win32 (`WS_EX_NOACTIVATE`، `UI Automation`، اختصارات النظام، وشريط المهام).
- **GitHub Actions CI/CD & Release Automation**:
  - بناء تلقائي لنسختي macOS (`.dmg`) و Windows (`.exe` / `.msi`) عند دفع أي وسم إصدار `v*`.
