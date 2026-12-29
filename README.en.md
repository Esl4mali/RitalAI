<div align="center">

<img src="docs/logo.png" width="128" height="128" alt="RitalAI" />

# RitalAI Translate

**AI translation and writing on top of any app, for macOS, Windows and Android**

[العربية](README.md) · **English**

<p>
  <a href="https://github.com/Esl4mali/RitalAI/releases/latest"><img src="https://img.shields.io/github/v/release/Esl4mali/RitalAI?style=flat-square&color=22D3EE" alt="Release" /></a>
  <a href="https://github.com/Esl4mali/RitalAI/releases"><img src="https://img.shields.io/github/downloads/Esl4mali/RitalAI/total?style=flat-square&color=10B981" alt="Downloads" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-6366F1?style=flat-square" alt="MIT" /></a>
  <img src="https://img.shields.io/badge/macOS_14+_%7C_Windows_10/11_%7C_Android_10+-0E1420?style=flat-square" alt="Platforms" />
</p>

<p>
  <a href="https://github.com/Esl4mali/RitalAI/releases/download/v2.0.1/RitalAI-2.0.1.dmg"><img src="https://img.shields.io/badge/Download_for_macOS-111827?style=for-the-badge&logo=apple&logoColor=white" height="44" alt="Download for macOS" /></a>
  <a href="https://github.com/Esl4mali/RitalAI/releases/download/v2.0.1/RitalAI_2.0.1_x64-setup.exe"><img src="https://img.shields.io/badge/Download_for_Windows-0078D4?style=for-the-badge&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCIgZmlsbD0iI2ZmZiI%2BPHBhdGggZD0iTTIgMmg5LjV2OS41SDJ6TTEyLjUgMkgyMnY5LjVoLTkuNXpNMiAxMi41aDkuNVYyMkgyek0xMi41IDEyLjVIMjJWMjJoLTkuNXoiLz48L3N2Zz4%3D&logoColor=white" height="44" alt="Download for Windows" /></a>
  <a href="https://github.com/Esl4mali/RitalAI/releases/download/v2.0.1/RitalAI-2.0.1-arm64-v8a.apk"><img src="https://img.shields.io/badge/Download_for_Android-2E7D32?style=for-the-badge&logo=android&logoColor=white" height="44" alt="Download for Android" /></a>
</p>

<sub>[MSI](https://github.com/Esl4mali/RitalAI/releases/download/v2.0.1/RitalAI_2.0.1_x64_en-US.msi) · [Android 32-bit](https://github.com/Esl4mali/RitalAI/releases/download/v2.0.1/RitalAI-2.0.1-armeabi-v7a.apk) · [All releases](https://github.com/Esl4mali/RitalAI/releases)</sub>

</div>

Select text, or drag the bubble onto a paragraph, and get a translation, fix or explanation right where you are. Free and open source, and translation works **without an API key**.

## 📸 Screenshots

The Windows and Android pictures are captures of the running app. The macOS ones are rendered from the app's own views with sample data.

### Android

<table>
  <tr>
    <td width="25%" align="center" valign="top"><img src="docs/screenshots/android-home.png" alt="Home" /><br/><sub><b>Home</b></sub></td>
    <td width="25%" align="center" valign="top"><img src="docs/screenshots/android-popup.png" alt="Translation in a small popup" /><br/><sub><b>Translation in a small popup</b></sub></td>
    <td width="25%" align="center" valign="top"><img src="docs/screenshots/android-menu.png" alt="The menu, with Copy next to Translate" /><br/><sub><b>The menu, with Copy next to Translate</b></sub></td>
    <td width="25%" align="center" valign="top"><img src="docs/screenshots/android-tool.png" alt="A tool page" /><br/><sub><b>A tool page</b></sub></td>
  </tr>
</table>

### Windows

<table>
  <tr>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/windows-menu.png" alt="The menu on selected text" /><br/><sub><b>The menu on selected text</b></sub></td>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/windows-translate.png" alt="Translation in place" /><br/><sub><b>Translation in place</b></sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/windows-image.png" alt="Text from an image, and image analysis" /><br/><sub><b>Text from an image, and image analysis</b></sub></td>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/windows-bar.png" alt="The “Ask or type” bar" /><br/><sub><b>The “Ask or type” bar</b></sub></td>
  </tr>
</table>

### macOS

<table>
  <tr>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/radial-menu.png" alt="Menu and floating icon" /><br/><sub><b>Menu and floating icon</b></sub></td>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/translation-result.png" alt="Instant translation" /><br/><sub><b>Instant translation</b></sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/quick-panel.png" alt="Chat" /><br/><sub><b>Chat</b></sub></td>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/more-tools-panel.png" alt="More tools" /><br/><sub><b>More tools</b></sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/smart-converter-card.png" alt="Smart converter" /><br/><sub><b>Smart converter</b></sub></td>
    <td width="50%" align="center" valign="top"><img src="docs/screenshots/settings-appearance.png" alt="Appearance" /><br/><sub><b>Appearance</b></sub></td>
  </tr>
</table>

## ✨ Features

### 🌍 Translation
- **5 engines**, switched instantly: Google, Apple (macOS) or ML Kit (Android), MyMemory, LibreTranslate and an AI model.
- **Offline translation** with Apple On-Device (macOS 15+) and ML Kit packs on Android.
- Smart language strip, 22 languages with search and pinning.
- Your own glossaries in `CSV`, `TSV` or `JSON`.

### 🫧 Floating bubble and capture
- **Drag and drop:** drag the bubble over a paragraph; the whole paragraph is highlighted and captured on release.
- **Compact popup** on selection, with smart action ranking.
- **Image text recognition (OCR)** on macOS, Windows and Android.
- **AI image analysis** on macOS, Windows and Android, with a provider that accepts images.
- **Replace text** directly in the app you are typing in.
- Sleep mode shrinks the bubble when idle.

### ✍️ Writing tools
- Grammar fix, rewrite, summarize, expand, explain, simplify and key points.
- **11 tones** and smart replies.
- Custom prompts, read aloud, and follow-up on any result.

### 🤖 AI
- **11 providers:** Gemini · OpenAI · Anthropic · OpenRouter · DeepSeek · xAI · Groq · Mistral · Ollama, a custom endpoint and a free mode.
- **Free automatic mode** with no key, through Kilo (after you consent), with fallback when a model stalls.
- One-click OpenRouter sign-in, and local models through Ollama.

### 🧰 Extras
- **Smart converter** for currencies, units, `HEX` colors, math and `JSON`.
- System Dictionary, Wikipedia and `.auraext` extensions.
- Themes and custom colors, light and dark, liquid glass on macOS.

### 🔒 Privacy and security
- Skips password fields and never sends `Ctrl+C` to Windows terminals.
- macOS and Windows updates are `Ed25519`-signed and `SHA-256`-verified.
- See the [threat model](THREAT-MODEL.md).

### ♿ Accessibility
- `VoiceOver`, `TalkBack` and keyboard navigation, readable contrast, and Reduce Motion support.

### 📱 Android extras
- Text selection menu, Quick Settings tile, text and image sharing. About 8.5 MB.

## 📦 Installation

| Platform | Steps |
| :--- | :--- |
| 🍎 **macOS 14+** (Apple Silicon and Intel) | Drag to Applications and open. macOS 15+: **System Settings → Privacy & Security → Open Anyway**. Then allow Accessibility and Screen Recording. |
| 🪟 **Windows 10/11** | Run the installer; the app lives in the system tray. |
| 🤖 **Android 10+** | Install the APK, then allow Display over other apps and Accessibility. |

## ⌨️ Shortcuts

| Action | macOS | Windows | Android |
| :--- | :---: | :---: | :---: |
| Quick Panel | `⌥ Space` | `Ctrl + Shift + Space` | App icon or Quick Tile |
| Capture and translate | Drag bubble or select | `Alt + Shift + T` | Drag bubble or selection menu |
| Image `OCR` | `⌥ ⇧ S` | `Alt+Shift+O` | Share image |

## 🛠️ Build from source

```bash
# macOS
bash scripts/build_app.sh

# Windows
cd windows && npm ci && npm run tauri build

# Android
cd android && gradle :app:assembleRelease
```

## 🤝 Contributing

Report bugs and ideas in [Issues](https://github.com/Esl4mali/RitalAI/issues); pull requests are welcome. See the [changelog](CHANGELOG.md).

## 📄 License

[MIT](LICENSE)
