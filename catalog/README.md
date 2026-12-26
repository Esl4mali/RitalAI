# Shared AI contract (macOS, Windows, Android)

`models.json` is the only place model ids are maintained. Every app bundles a copy and refreshes it
from `https://raw.githubusercontent.com/Esl4mali/RitalAI/main/catalog/models.json`.

## Catalogue
- Bundled copy is used first. Refresh in the background at most once every 24 h, 5 s timeout, 256 KB cap.
  On any failure, `schema != 1`, missing required provider key, invalid model id, or older `updated` date,
  keep the last good copy. Never block a request on the refresh.
- The remote file may only change **model ids**. Hosts are hard-coded in the apps:
  - `kilo` -> `https://ai-gateway.kilo.ai/api/v1`
  Unknown `source` values are skipped.
- Required provider keys: `gemini`, `openai`, `anthropic`, `openrouter`, `deepseek`, `xai`, `groq`, `mistral`.
  Model ids must match `^[A-Za-z0-9~][A-Za-z0-9._:/~@-]{0,159}$` and never contain `..`.
- A blank model, or a saved model listed in `retired` (case-insensitive, ignoring a leading `models/`),
  resolves to the provider's `default`. A model the user picked that is not in `retired` is always respected.

## `auto` provider: "Automatic (free)"
- New provider with raw id `auto`, first in the list, needs no key, default for **new** installs.
  Existing users keep their provider, except that one that needs a key and has none moves to `auto`.
  The translation engine setting is separate and does not change (Google stays the keyless default).
- **Consent first.** The only keyless source, Kilo, may route to providers that log prompts and use
  them to improve their services. Nothing is sent to it before the user agrees. On the first AI
  action, show inline, in the same popup, not a separate window: a one-line explanation and two choices:
  "Use the free source" and "Sign in with OpenRouter". Remember the answer; settings can revoke it.
  After agreeing, continue the action the user asked for.
- Tries `auto` entries in order. Sends no Authorization header and no user identifier.
- Move to the next entry on 400, 401, 402, 403, 404, 408, 429, 5xx, network error, or no visible token
  (content or reasoning) within **7 s**, but only while nothing has been shown yet. Never retry after
  the first visible token.
- On a first-visible-token timeout or transient network/5xx/408 error, demote that entry for **90 s**
  before retrying it in the same session.
- After a 429 skip that entry for `Retry-After` seconds (supports numeric seconds and RFC-7231 HTTP-date;
  60 s when absent, capped at 24 h / 86400 s); after 401/403/404 skip it for the rest of the session.
  A 400 may be the text's fault (too long, for example), so it drops an entry for the session only when
  another entry accepts the same request. Never try to get around a limit.
- When everything is exhausted show: free limit reached, wait a little or sign in with OpenRouter,
  with a button that starts the sign-in.
- There is no key here, so 401/402/403 means "free source unavailable", never "wrong key". If every
  entry timed out, say timeout; if every request failed offline, say offline.
- An action waiting for consent or sign-in resumes only after that consent or sign-in succeeds, with the
  current text, and never after its popup was closed or its text changed.
- Images: `auto` is text only. Offer sign-in or a key instead.
- `reasoningEffort`, when present (`none`, `minimal`, `low`, `medium`, `high`), is sent as `reasoning_effort`.

## OpenRouter sign-in (PKCE, S256)
- `verifier`: 32+ random bytes, base64url without padding. `challenge` = base64url(SHA-256(verifier)).
- Desktop: listen on `127.0.0.1` only, random port, one request, 5 min limit. Open
  `https://openrouter.ai/auth?callback_url=http://localhost:<port>/callback&code_challenge=...&code_challenge_method=S256&key_label=RitalAI&state=<random>`.
  Reject a callback whose `state` differs. Reply with a small "you can close this page" page.
- Android and desktop fallback: same URL without `callback_url` and `state`; the site shows a code
  that the user pastes (single use, 10 min).
- Exchange: `POST https://openrouter.ai/api/v1/auth/keys` with `code`, `code_verifier`,
  `code_challenge_method: "S256"`; response `key`. Store it only in the platform secure store as the
  normal `openrouter` key, select `openrouter`, and offer sign out (delete the key). Never log codes or keys.

Deliberately not offered without a key:
- OpenCode Zen: its docs say free chat models require the OpenCode client.
- OVHcloud AI Endpoints: anonymous use is meant for its playground, and a test on 2026-12-23 was cut
  off with `ratelimit-limit: 1` per year after a handful of requests.

## Connection test
- One streaming request, prompt "Reply with OK.", success on the first content **or reasoning** token,
  then cancel. Whole-test limit 8 s. No model-list download first: resolve the model from the catalogue.
- Refresh the live model list separately, in the background, only after success.
- Must not cancel or reuse the state of a running user request. The button turns into Cancel.
- Run automatically about 700 ms after a key is pasted, and detect the provider from the prefix:
  `sk-or-` openrouter, `sk-ant-` anthropic, `gsk_` groq, `AIza` gemini, `xai-` xai,
  `sk-proj-` openai. Plain `sk-` is ambiguous: keep the selected provider.
- On "model not found" retry once with the provider default, tell the user which model was used, and
  select that default when it works, so real requests do not keep using the missing model.
- A pasted key must not replace a stored key, base URL, model or provider until the test has run.
  Save it unless the result is "bad key" (so it can still be saved offline).
- Errors are localized (ar/en) in these classes: bad key (401/403), limit reached (429), no credit (402),
  model unavailable (404 or a 400 naming the model), timeout, offline, server error. Raw text goes under "details".

## Requests
- **Fast-Task Split (`isFastTask` / `fast`):**
  - **Quick Popup** (`PopupView` / `PopupWindow` / `RitalPopup`) actions pass `isFastTask = true` / `fast = true`,
    and quick translation / fix-grammar actions turn reasoning down where supported for fast response:
    Gemini 3+/4 `thinkingLevel: MINIMAL` with the existing fallback; OpenAI `gpt-5`+ and `gpt-oss`
    `reasoning_effort: "low"` and no `temperature` for `gpt-5`+/o-series. If a provider answers 400
    naming the parameter, retry once without it.
  - **Full Quick Panel** (`QuickPanelView` / `QuickPanelWindow` / `QuickPanelScreen`): `Ask AI`,
    `Explain`, `Expand`, `Tone`, `Custom Prompts`, and `Follow-up` pass `isFastTask = false` / `fast = false`
    so creative and analytical prompts are not clamped to low-temperature / minimal-reasoning mode.
- Normal requests: connect 8 s, first token 25 s, then 30 s between chunks. No 90-120 s blanket wait.
- Local servers (Ollama, and Custom on a loopback host) get 120 s for the first token: loading a model is slow.
- An error after the first visible token keeps the partial answer on screen, with the error below it.
- A provider-level Custom/Ollama key is sent only to the base URL it was saved for.

## Updater integrity (Ed25519 + SHA-256)
- Release downloads are pinned to `https://github.com/Esl4mali/RitalAI/releases/download/...` (plus
  verified GitHub release CDN redirects only) and capped at 200 MB.
- **macOS & Windows:** Verify both the GitHub API SHA-256 `digest` and the detached `<asset>.sig`
  (base64 64-byte Ed25519 signature over the 32-byte raw SHA-256 digest, verified against the pinned
  public key; `.sig` downloads follow the same HTTPS allowlist and a 4 KB cap).
  - If `<asset>.sig` is present in release `assets[]` and fails download, decoding, or signature
    verification, **abort immediately** with zero fallback.
  - SHA-256-only fallback is allowed only when the target release has no matching `.sig` asset
    (compatibility with releases published before `.sig` rollout).
- **Android:** Enforces SHA-256 verification when published, stable APK signing-certificate continuity,
  and copy + re-verify inside private `filesDir/updates/` before launching `ACTION_VIEW`.

## FreeLLMAPI preset
- Under "Custom": fills `http://localhost:3001/v1` and model `auto`, key prefix `freellmapi-`.
