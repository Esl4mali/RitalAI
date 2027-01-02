# Threat model: RitalAI
<!-- threat-model-format: 1 -->

## System
RitalAI is an open-source, client-side desktop and mobile translation and AI writing assistant shipping three native apps from one repository: macOS (`Sources/` — SwiftUI/AppKit, ad-hoc signed Universal `.dmg`), Windows (`windows/` — Tauri v2 Rust + React/TypeScript `.exe`/`.msi`), and Android (`android/` — Kotlin + Jetpack Compose `.apk`). There is no RitalAI backend server; each client talks directly to third-party translation/AI APIs, GitHub Releases, and a shared model catalogue (`catalog/models.json`). Unit tests (`Tests/`, `windows/tests/`, `android/app/src/test/`), `docs/`, and local build scripts do not ship inside end-user binaries.

## Principals
- P1 Remote network / CDN / third-party API server: Controls HTTP responses, redirects, headers, SSE streams, and remote `catalog/models.json` or GitHub Release metadata when compromised or MITMed. Trusted for: returning non-executable text/JSON within declared bounds.
- P2 Untrusted content on screen or in clipboard: Arbitrary text, URLs, passwords, images, and UI trees displayed by other apps (browsers, chats, PDFs, terminals, password managers). Controls: selected text, Accessibility/UIA node contents, clipboard contents. Trusted for: nothing.
- P3 Untrusted imported file author: Creator of shared `.auraext` extension files or `CSV`/`TSV`/`JSON` glossary files imported by the user. Controls: file size, JSON/CSV structure, extension endpoints and IDs. Trusted for: nothing until reviewed by the user.
- P4 Local unprivileged co-resident app / process: Another app on the user's device (e.g., an Android app with zero special permissions, a local browser tab, or a same-user desktop process). Controls: public Android Intents, connections to `127.0.0.1` loopback ports during OAuth, files in shared external/temp directories. Trusted for: nothing.
- P5 Local user (device owner): Operates the app, chooses providers, grants OS permissions, pastes API keys, and triggers actions. Trusted for: choosing their own local Ollama/Custom servers and approving consent prompts.

## Assets
- A1 Provider API keys & OpenRouter OAuth tokens: Theft incurs direct financial charges or private account compromise.
- A2 Sensitive user screen/clipboard text (passwords, PINs, private chats, confidential documents): Unauthorized capture or transmission to third-party/logging APIs causes credential or privacy loss.
- A3 Code execution integrity on the user's device: Compromised in-app updates, CI artifacts, or extensions lead to arbitrary code execution with the user's Accessibility/Screen Recording privileges.
- A4 Host application stability and user data: Unintended `Ctrl+C` in terminals kills running work; corrupting clipboard or replacing wrong text destroys user data.

## Wanted
- W1 Arbitrary code execution or tampered binary installation through in-app updaters or CI/release workflows. Where: S1, S6. Why: compromises A3 with elevated OS permissions.
- W2 API key or OAuth token leakage to plaintext disk, logs, untrusted WebViews, wrong Custom/Ollama servers, or non-HTTPS/redirected hosts. Where: S2, S3. Why: directly exposes A1.
- W3 Silent capture, preview, history storage, or network transmission of password/sensitive fields or text before user consent. Where: S3, S4. Why: violates A2 and Android Accessibility policy.
- W4 Local file read, SSRF, command/argument injection, or built-in extension hijacking via `.auraext` / glossary imports or IPC. Where: S5. Why: breaches A1, A2, A3.
- W5 Unauthenticated external Intent hijacking or OAuth loopback interception/DoS by co-resident local apps. Where: S2, S4. Why: compromises A1 and A2.

## Not wanted
- N1 Lack of Apple Developer ID notarization or Windows Authenticode certificate while the owner holds no paid signing certificates. Reason: accepted operational constraint — integrity relies on GitHub API SHA-256 + embedded Ed25519 verification instead. Source: owner decision (2026-12-26).
- N2 Prompts logged by Kilo AI Gateway after the user explicitly accepts the inline consent prompt. Reason: accepted trade-off explicitly disclosed to the user before transmission. Source: `catalog/README.md`.
- N3 Code inside `docs/`, `Tests/`, `windows/tests/`, `android/app/src/test/`, and `ScreenshotExporter.swift` (unless shipped and reachable without `--export-screenshots`). Reason: does not ship as runtime functionality. Source: repository layout.

## Validation
- V1 Every finding must cite exact `file:line`, name the lower-trust principal (P1–P4), trace the concrete input/trigger to the sink, and state the violated invariant or asset (A1–A4).
- V2 Verify pure-core security invariants via offline unit suites: `swift test` (macOS), `cargo test --locked` and `npm test` (Windows), `gradle testDebugUnitTest` (Android), and `node scripts/check_models.mjs --offline`.

## Surfaces

### S1 In-app updaters & binary verification
- paths: `Sources/RitalAICore/Services/UpdateService.swift`, `Sources/RitalAI/System/AppUpdaterManager.swift`, `windows/src-tauri/src/update.rs`, `android/app/src/main/java/com/ritalai/app/core/service/UpdateService.kt`, `android/app/src/main/java/com/ritalai/app/system/ApkUpdater.kt`, `android/app/src/main/res/xml/file_paths.xml`
- reached by: P1, P4
- input: GitHub Releases API JSON, download URLs, HTTP redirects, installer bytes (`.dmg`, `.exe`, `.msi`, `.apk`), detached `.sig` payloads.
- invariants:
  - I1 Update downloads must use `https://` pinned to `github.com/Esl4mali/RitalAI/releases/download/` (and allowed GitHub asset CDN redirect hosts only), capped at 200 MB (4 KB for `.sig`). Enforced: `windows/src-tauri/src/update.rs` `is_allowed_update_url`; `android/.../ApkUpdater.kt` `downloadAndInstall`; `Sources/.../UpdateService.swift` `isAllowedDownloadURL`.
  - I2 Downloaded installers must verify cryptographic integrity (SHA-256 `digest` + pinned Ed25519 `.sig` on desktop, or stable signing-certificate continuity + private-directory re-verification on Android) before execution/installation. Enforced: `windows/src-tauri/src/update.rs` `download_and_launch_update`; `android/.../ApkUpdater.kt` `isInstallableUpgrade`; `Sources/.../AppUpdaterManager.swift` `verifyMountAndInstall`.
- sinks: `hdiutil attach` / `/usr/bin/open` (macOS), `Command::new` / `msiexec` (Windows), `ACTION_VIEW` APK installer / `FileProvider` (Android).

### S2 Credential storage & OpenRouter PKCE OAuth
- paths: `Sources/RitalAICore/Services/KeychainStore.swift`, `Sources/RitalAICore/Services/OpenRouterAuth.swift`, `Sources/RitalAICore/Services/LoopbackCallbackServer.swift`, `Sources/RitalAI/System/OpenRouterSignIn.swift`, `windows/src-tauri/src/settings.rs`, `windows/src-tauri/src/oauth.rs`, `android/app/src/main/java/com/ritalai/app/data/SecureKeyStore.kt`, `android/app/src/main/java/com/ritalai/app/core/service/OpenRouterAuth.kt`, `android/app/src/main/java/com/ritalai/app/core/service/KeyServer.kt`
- reached by: P1, P4, P5
- input: API keys, OAuth PKCE callback HTTP requests on `127.0.0.1`, pasted OAuth codes, Custom/Ollama base URLs.
- invariants:
  - I3 API keys and OpenRouter keys are stored only in OS secure storage (Keychain / Credential Manager / EncryptedSharedPreferences-Keystore) or session-only RAM fallback; never logged or returned to WebViews. Enforced: `windows/src-tauri/src/settings.rs` `save_api_key`; `android/.../SecureKeyStore.kt` `setApiKey`; `Sources/.../KeychainStore.swift` `saveKey`.
  - I4 PKCE uses >=32 random bytes (S256), desktop loopback binds `127.0.0.1` only, and callbacks with mismatched `state` are rejected. Enforced: `Sources/.../OpenRouterAuth.swift` `verifyCallback`; `windows/src-tauri/src/oauth.rs` `parse_callback`; `android/.../OpenRouterAuth.kt` `generateVerifier`.
  - I5 Provider-level Custom/Ollama keys are transmitted only to the normalized `baseURL` they were saved for. Enforced: `Sources/.../SettingsStore.swift` `isKeyForCurrentServer`; `windows/src-tauri/src/ai_request.rs` `provider_key_fits`; `android/.../KeyServer.kt` `matches`.
- sinks: OS credential stores, loopback sockets, outbound `Authorization` / `x-api-key` / `x-goog-api-key` headers.

### S3 AI, translation & remote model catalogue networking
- paths: `catalog/models.json`, `Sources/RitalAICore/Models/ModelCatalog*.swift`, `Sources/RitalAICore/Services/AI*.swift`, `Sources/RitalAICore/Services/AutoFreeRouter.swift`, `Sources/RitalAICore/Services/ModelCatalog*.swift`, `Sources/RitalAICore/Services/FreeTranslationService.swift`, `windows/src-tauri/src/ai*.rs`, `crates/ritalai-core/src/auto_failover.rs`, `crates/ritalai-core/src/catalog.rs`, `windows/src-tauri/src/catalog.rs`, `windows/src-tauri/src/translate.rs`, `android/app/src/main/java/com/ritalai/app/core/model/ModelCatalog.kt`, `android/app/src/main/java/com/ritalai/app/core/service/AI*.kt`, `android/app/src/main/java/com/ritalai/app/core/service/AutoFallback.kt`, `android/app/src/main/java/com/ritalai/app/core/service/FreeTranslationService.kt`, `android/app/src/main/java/com/ritalai/app/data/CatalogStore.kt`, `android/app/src/main/res/xml/network_security_config.xml`
- reached by: P1, P2, P5
- input: Remote `models.json`, HTTP/SSE responses, user-configured server URLs, selected text/images.
- invariants:
  - I6 Remote `models.json` may change only model IDs (hosts hard-coded in app), enforces `schema == 1`, required 8-provider map, model-ID regex, 256 KB cap, and never downgrades a newer cached copy. Enforced: `crates/ritalai-core/src/catalog.rs` `parse`; `android/.../ModelCatalog.kt` `parse`; `Sources/.../ModelCatalog.swift` `decode`.
  - I7 No text is sent to keyless `auto` (`kilo`) before explicit user consent; `auto` requests carry no `Authorization` header or user ID. Enforced: `Sources/.../AIRequestBuilder.swift` `makeStreamingRequest`; `windows/src-tauri/src/ai.rs` `stream_auto_inner`; `android/.../AIService.kt` `streamAuto`.
  - I8 Non-loopback endpoints require `https://` (HTTP permitted only for loopback hosts). Enforced: `android/app/src/main/res/xml/network_security_config.xml`; `android/.../AIRequestBuilder.kt` `isLocalDevelopmentHost`; `Sources/.../FreeTranslationService.swift` `isAllowedServerURL`; `crates/ritalai-core/src/url_policy.rs`.
- sinks: Outbound HTTP/TLS clients, SSE decoders, local disk cache.

### S4 OS integration, Accessibility, clipboard, IPC & Android Intents
- paths: `Sources/RitalAI/System/TextSelection*.swift`, `Sources/RitalAI/System/ScreenCapture*.swift`, `Sources/RitalAI/Windows/*.swift`, `windows/src-tauri/src/lib.rs`, `windows/src-tauri/src/win_system.rs`, `windows/src-tauri/tauri.conf.json`, `windows/src-tauri/capabilities/*.json`, `windows/src/windows/*.tsx`, `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/java/com/ritalai/app/MainActivity.kt`, `android/app/src/main/java/com/ritalai/app/system/ProcessTextActivity.kt`, `android/app/src/main/java/com/ritalai/app/system/BubbleQuickActivity.kt`, `android/app/src/main/java/com/ritalai/app/system/RitalAccessibilityService.kt`, `android/app/src/main/java/com/ritalai/app/system/FloatingBubbleService.kt`, `android/app/src/main/res/xml/backup_rules.xml`, `android/app/src/main/res/xml/data_extraction_rules.xml`
- reached by: P2, P4, P5
- input: Accessibility/UIA trees, clipboard contents, mouse/keyboard hooks, WebView IPC messages, Android Intents.
- invariants:
  - I9 Internal bubble-capture extras on Android are accepted only via non-exported `BubbleQuickActivity` / process-local handoff tokens; exported `ProcessTextActivity` and `MainActivity` reject external control extras. Enforced: `android/app/src/main/AndroidManifest.xml` (`exported="false"`); `android/.../ProcessTextActivity.kt` `isInternalBubbleActivity`; `android/.../MainActivity.kt`.
  - I10 Windows WebViews run under a strict CSP disallowing `unsafe-eval` and inline scripts, with zero `dangerouslySetInnerHTML`. Enforced: `windows/src-tauri/tauri.conf.json` `security.csp`.
  - I11 Sensitive Android key/history/glossary files are excluded from cloud backup and device transfer. Enforced: `android/app/src/main/res/xml/backup_rules.xml`; `android/app/src/main/res/xml/data_extraction_rules.xml`.
  - I14 Windows screen translation captures one monitor only after the user's shortcut or click, keeps the picture in memory, recognises text on the device and drops the picture when its window closes; only the text the user picked goes to the chosen translation engine. Typed language codes are limited to letters, digits and dashes before they reach a URL. Enforced: `windows/src-tauri/src/lib.rs` `translate_screen`, `close_screen`; `windows/src-tauri/src/models.rs` `is_language_code`.
- sinks: Synthetic `Cmd+C`/`Cmd+V`/`Ctrl+C`, clipboard mutation, UIA/AX text replacement, WebView DOM, Tauri IPC commands.

### S5 Extensions (`.auraext`), glossaries, external URLs & Shortcuts
- paths: `Sources/RitalAICore/Models/ExtensionModels.swift`, `Sources/RitalAICore/Services/DictionaryAndReferenceService.swift`, `Sources/RitalAI/System/NativeReferenceBridge.swift`, `windows/src-tauri/src/extensions.rs`, `windows/src/lib/tauri.ts`, `android/app/src/main/java/com/ritalai/app/data/GlossaryAndExtensionStore.kt`, `android/app/src/main/java/com/ritalai/app/core/service/DictionaryAndReferenceService.kt`
- reached by: P2, P3, P5
- input: Imported `.auraext` JSON, `CSV`/`TSV`/`JSON` glossary files, selected text substituted into `{text}` templates.
- invariants:
  - I12 External URL launches are restricted to `http://` and `https://` schemes, and extension `jsonAPI` endpoints enforce HTTPS/loopback-only URL policy without SSRF/parser bypasses. Enforced: `windows/src/lib/tauri.ts` `openExternalUrl`; `Sources/.../QuickPanelController.swift` `runExternalExtension`; `android/.../SystemHelpers.kt` `openUrl`.
- sinks: `/usr/bin/shortcuts` subprocess (macOS), outbound `jsonAPI` HTTP requests, browser `open` handlers, persistent settings/glossary files.

### S6 CI/CD, release packaging & model monitoring
- paths: `.github/workflows/*.yml`, `scripts/*`, `android/app/build.gradle.kts`
- reached by: P1, P5
- input: Upstream GitHub Actions, dependency registries, git tags, live model lists, GitHub Secrets (`ANDROID_KEYSTORE_*`, `RITALAI_ED25519_PRIVATE_KEY`).
- invariants:
  - I13 Android release builds must be signed with the stable CI keystore and verified not to be `CN=Android Debug` via `apksigner` before publishing; release workflows pin GitHub Actions to commit SHAs and sign desktop installer digests with Ed25519. Enforced: `.github/workflows/release.yml`; `scripts/sign_release.mjs`.
- sinks: Published GitHub Release assets, GitHub Issues, release signing keystores.

## Global invariants
- G1 Nothing from selected text is transmitted to any AI/translation server automatically before user action (except when the user explicitly opts into `translateAfterDrop`, which still respects `freeSourceConsent`), and password/concealed fields are never captured. Enforced: `Sources/.../QuickPanelController.swift`; `Sources/.../TextSelectionService.swift`; `windows/src-tauri/src/win_system.rs`; `android/.../RitalAccessibilityService.kt`.
- G2 Secret credentials (API keys, OAuth verifier/code/key) are never written to logs, crash errors, or analytics. Enforced: `android/.../AIService.kt` `sanitizeMalformedHeaderError`; `windows/src-tauri/src/ai.rs` `exchange_openrouter_code`; `Sources/.../OpenRouterAuth.swift`.
