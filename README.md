<div align="center">
  <p>
    <a href="README.md"><img src="https://img.shields.io/badge/%F0%9F%8C%90-English-22D3EE?style=for-the-badge" alt="English" /></a>
    <a href="README.ar.md"><img src="https://img.shields.io/badge/%F0%9F%8C%90-%D8%A7%D9%84%D8%B9%D8%B1%D8%A8%D9%8A%D8%A9-1E293B?style=for-the-badge" alt="العربية" /></a>
  </p>
  <img src="docs/logo.png" width="112" height="112" alt="RitalAI Logo" />
  <h1>RitalAI — Smart Translation &amp; Writing Assistant</h1>
  <p><strong>A fast floating desktop assistant for instant translation and AI writing on macOS &amp; Windows</strong></p>

  <p>
    <a href="https://github.com/Esl4mali/RitalAI/releases/latest"><img src="https://img.shields.io/badge/Download-Latest%20Release-22D3EE?style=for-the-badge&logo=github" alt="Download Latest Release" /></a>
    <a href="https://github.com/Esl4mali/RitalAI/releases"><img src="https://img.shields.io/github/downloads/Esl4mali/RitalAI/total?style=for-the-badge&color=10B981&label=Downloads" alt="Total Downloads" /></a>
    <a href="https://github.com/Esl4mali/RitalAI/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/Esl4mali/RitalAI/ci.yml?style=for-the-badge&label=Build" alt="CI Status" /></a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Universal-0E1420?style=flat-square&logo=apple" alt="macOS Universal" />
    <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-0E1420?style=flat-square&logo=windows" alt="Windows x64" />
    <img src="https://img.shields.io/badge/License-MIT-6366F1?style=flat-square" alt="MIT License" />
  </p>
</div>

---

## Direct Download & Quick Install

Get the latest pre-built release directly from **[GitHub Releases](https://github.com/Esl4mali/RitalAI/releases/latest)**:

| Platform | Direct Download | Quick Install |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon & Intel — Universal) | [**Download RitalAI-1.0.0.dmg**](https://github.com/Esl4mali/RitalAI/releases/download/v1.0.0/RitalAI-1.0.0.dmg) *(3.6 MB)* | 1. Open the DMG and drag `RitalAI.app` into `Applications`.<br/>2. On first launch, right-click → **Open** (or click **Open Anyway** in Privacy & Security).<br/>3. Grant **Accessibility** and **Screen Recording** permissions for drag-to-select and screen OCR. |
| **Windows 10 / 11** (Standard Setup) | [**Download RitalAI_1.0.0_x64-setup.exe**](https://github.com/Esl4mali/RitalAI/releases/download/v1.0.0/RitalAI_1.0.0_x64-setup.exe) *(4.0 MB)* | 1. Run the installer and follow the quick setup wizard.<br/>2. **RitalAI** launches in the system tray with its floating edge bubble.<br/>3. Press `Alt + Space` anywhere to open the Quick Panel. |
| **Windows 10 / 11** (MSI Package) | [**Download RitalAI_1.0.0_x64_en-US.msi**](https://github.com/Esl4mali/RitalAI/releases/download/v1.0.0/RitalAI_1.0.0_x64_en-US.msi) *(5.8 MB)* | Standard Windows Installer package suitable for managed or enterprise deployment. |

> **Tip:** You can start translating immediately for free using **Google Direct**, **MyMemory**, or **Apple On-Device** (on macOS 15+) **without any API key**, then bring your own API key anytime for full AI writing tools.

---

## Usage Walkthrough & Screenshots

### 1. Edge-Peek Floating Bubble, Drag-to-Select & Radial Orbit Menu
The floating bubble rests half-tucked against the screen edge and slides out on hover. Drag and drop it over any text to automatically highlight and capture the **full paragraph**, or highlight text manually to reveal the smooth **Radial Orbit Menu**.

<p align="center">
  <img src="docs/screenshots/radial-menu.png" width="680" alt="RitalAI Radial Orbit Menu and Floating Bubble" />
</p>

### 2. Instant Translation & One-Click Engine Switcher
Clicking Translate smoothly morphs the orbit into a dynamic result card with **one-click switching** across 5 translation engines (`Google`, `Apple`, `MyMemory`, `LibreTranslate`, and `AI Model`), persisting your choice as the default alongside Copy, Replace, and Read Aloud buttons.

<p align="center">
  <img src="docs/screenshots/translation-result.png" width="540" alt="RitalAI Translation Result and Engine Switcher" />
</p>

### 3. More Tools & External Extensions Panel
Click the **More** icon on the orbit to access every writing tool (Tone Change, Smart Reply, Expand, Explain), built-in references (Dictionary, Wikipedia, Read Aloud), and external extensions such as **Almaany**, **Reverso Context**, and **Perplexity AI**.

<p align="center">
  <img src="docs/screenshots/more-tools-panel.png" width="520" alt="RitalAI More Tools and Extensions Panel" />
</p>

### 4. Offline Smart Converters & Instant References
**RitalAI** automatically detects HEX colors, currencies, units, temperatures, arithmetic expressions, and JSON payloads to display an instant conversion card without leaving your app.

<p align="center">
  <img src="docs/screenshots/smart-converter-card.png" width="500" alt="RitalAI Smart Converter Card" />
</p>

### 5. Quick Panel & Saved Models Switcher
The Spotlight-style Quick Panel opens right beside your cursor with your selected text, featuring a compact two-row service bar, a saved-models quick switcher, **Ask AI** with follow-up chat, and a history drawer of your last 30 actions.

<p align="center">
  <img src="docs/screenshots/quick-panel.png" width="490" alt="RitalAI Quick Panel" />
</p>

### 6. 10 AI Providers & Smart Searchable Model Dropdown
Supports 10 AI providers with crisp vector brand icons, direct **`Get API Key ↗`** links, a single smart searchable model dropdown that **auto-selects the best free model when left blank**, and full CRUD management for saved models.

<p align="center">
  <img src="docs/screenshots/settings-providers.png" width="760" alt="RitalAI AI Providers Settings" />
</p>

### 7. Shortcuts, Floating Bubble & Smart Interaction
Toggle automatic popup on text selection, adjust the radial orbit scale (`75%–135%`), control drag-to-select behavior and bubble idle opacity, and enable/disable or set the default among all 5 translation engines.

<p align="center">
  <img src="docs/screenshots/settings-shortcuts-engines.png" width="760" alt="RitalAI Shortcuts and Floating Bubble Settings" />
</p>

### 8. Appearance Studio, Themes & Custom Colors
Switch between Dark, Light, or System appearance, pick from curated accent themes including **Pure White**, **Pure Black**, and a **Custom Color Picker**, choose from 4 glass material styles, and preview changes live.

<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="760" alt="RitalAI Appearance Studio" />
</p>

---

## Complete Options & Features

### Activation & Controls
| Method | Description |
| :--- | :--- |
| **Edge-Peek Floating Bubble** | Half-tucked on the left or right edge with customizable opacity; reveals fully on hover. |
| **Drag & Drop (Full Paragraph)** | Drag the bubble over any text to highlight and capture the **entire paragraph** (with quick switching between word, sentence, and paragraph). |
| **Auto-Popup on Selection** | Toggleable ON/OFF in Settings — opens the radial menu after manual text selection while respecting only what you selected. |
| **Right-Click System Service (macOS)** | Native `Translate with RitalAI` context menu service available across apps. |
| **Global Keyboard Shortcuts** | Open the Quick Panel, Radial Orbit, or screen capture instantly from anywhere. |

### Default Keyboard Shortcuts
| Action | macOS | Windows |
| :--- | :---: | :---: |
| Open Quick Panel | `⌥ Space` | `Alt + Space` |
| Open Radial Orbit for Selection | Drag Bubble / Auto-Select | `Alt + Shift + T` |
| Circle to Search / Screen OCR | `⌥ ⇧ S` | — |
| Dismiss Popup | `Esc` | `Esc` |

### Translation & Writing Tools
- **5 Translation Engines:** `Google Direct` (ultra-fast), `Apple On-Device` (macOS 15+), `MyMemory`, `LibreTranslate` (self-hosted), and `AI Model`.
- **AI Writing Suite:** Grammar & Spelling Fix, Rewrite, Tone Change (11 tones), Summarize, Expand, Explain, Smart Reply, Alternative Phrasing, Ask AI with follow-up chat, and custom prompts (including full Arabic diacritics / Tashkeel).
- **Direct Actions:** **Replace Text** (pastes output straight back into the source app while preserving your clipboard), one-click Copy, and Text-to-Speech Read Aloud.
- **Automatic Text Direction:** Seamless `RTL` layout for Arabic and `LTR` layout for English detected automatically per text block.

### Supported AI Providers (BYOK — 10 Providers)
`Google Gemini` • `OpenAI` • `Anthropic Claude` • `OpenRouter` • `DeepSeek` • `xAI (Grok)` • `Groq` • `Mistral AI` • `Ollama (Local)` • `Custom (OpenAI-Compatible)`

- Direct **`Get API Key ↗`** link for every provider.
- Live model catalog fetching with instant search and **Auto Best Free Model** selection when left blank.
- Secure API key storage in **macOS Keychain** and **Windows Credential Manager**.
- Save, activate, edit, and delete multiple model profiles and switch between them directly inside the Quick Panel.

### Dictionaries, Smart Converters & Extensions
- Built-in macOS System Dictionary + **Free Dictionary API** + **Wikipedia** instant summaries (Arabic & English).
- Instant offline detection & conversion for **HEX/RGB/HSL colors**, **currencies**, **units & temperatures**, **math expressions**, and **JSON formatting**.
- Import custom `CSV` / `JSON` glossaries and external `.auraext` extensions (URL templates, JSON APIs, and Apple Shortcuts).

---

## License

Open-source under the [MIT License](LICENSE).
