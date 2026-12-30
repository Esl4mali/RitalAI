# Simpler UI Implementation Plan

**Goal:** the seven UX changes agreed on 2026-12-30, on the test branch `feat/desktop-icon-clicks`. No merge to main, no version bump.

**Constraints:** Arabic UI text is plain "white" Arabic (no local dialect). Single click on the floating icon is unchanged. No new dependencies.

**Verification:** no local Windows/Android/macOS builds; CI builds and tests all three after each push. Nothing is tried on a real device.

- [ ] **1. Arabic text:** replace the Egyptian strings on the three platforms.
- [ ] **2. Names:** menu "فهم" becomes "شرح"; "صياغة بديلة" (paraphrase) is no longer offered (the enum case stays, so saved data still loads); "إعادة صياغة" everywhere.
- [ ] **3. Home:** "ترجمة" first and full width, then تصحيح، رد، إعادة صياغة، تلخيص، شرح and "المزيد" (النبرة، توسيع، اسأل، السجل).
- [ ] **4. Full panel:** dictionary/wiki/search/extension chips show only after "المزيد".
- [ ] **5. One field on a tool page:** the bottom ask bar appears only with a result (always on the Ask page and the full panel).
- [ ] **6. macOS truncation:** title keeps its width, model chip shrinks; "استبدال" instead of "استبدال النص"; language chip says what it is.
- [ ] **7. Open app:** Windows goes to the home page, as macOS does.
