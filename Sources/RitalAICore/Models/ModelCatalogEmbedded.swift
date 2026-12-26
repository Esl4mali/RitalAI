// Copy of catalog/models.json, embedded so it works in `swift test` and in the packaged app.
// ModelCatalogTests fails when the two differ.
extension ModelCatalog {
    static let embeddedJSON = #"""
{
  "schema": 1,
  "updated": "2026-12-26",
  "auto": [
    { "source": "kilo", "model": "nvidia/nemotron-3.5-super-vl:free", "reasoningEffort": "none" },
    { "source": "kilo", "model": "upstage/solar-mini-4-5-free" },
    { "source": "kilo", "model": "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free", "reasoningEffort": "none" },
    { "source": "kilo", "model": "nvidia/nemotron-3.5-lightning:free", "reasoningEffort": "none" },
    { "source": "kilo", "model": "kilo-auto/free" }
  ],
  "providers": {
    "gemini": {
      "default": "gemini-3.6-flash",
      "suggested": ["gemini-3.6-flash", "gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-4-hydrogen", "gemini-4-neon"],
      "retired": ["gemini-2.0-flash", "gemini-2.0-flash-lite", "gemini-2.5-flash", "gemini-2.5-pro"]
    },
    "openai": {
      "default": "gpt-6-luna",
      "suggested": ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol", "gpt-6.3-astra"],
      "retired": []
    },
    "anthropic": {
      "default": "claude-haiku-5-5",
      "suggested": ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"],
      "retired": []
    },
    "openrouter": {
      "default": "google/gemma-4-31b-it:free",
      "suggested": [
        "google/gemma-4-31b-it:free",
        "google/gemma-4-26b-a4b-it:free",
        "nvidia/nemotron-3.5-super-vl:free",
        "z-ai/glm-5.3:free",
        "nvidia/nemotron-3.5-lightning:free",
        "openrouter/free"
      ],
      "retired": ["google/gemini-2.0-flash-exp:free", "deepseek/deepseek-chat-v3-0324:free", "meta-llama/llama-3.3-70b-instruct:free", "qwen/qwen3-235b-a22b:free"]
    },
    "deepseek": {
      "default": "deepseek-flash",
      "suggested": ["deepseek-flash", "deepseek-v4-pro"],
      "retired": []
    },
    "xai": {
      "default": "grok-4.20-0309-non-reasoning",
      "suggested": ["grok-4.20-0309-non-reasoning", "grok-4.3", "grok-4.7"],
      "retired": []
    },
    "groq": {
      "default": "openai/gpt-oss-20b",
      "suggested": ["openai/gpt-oss-20b", "openai/gpt-oss-120b", "qwen/qwen3.8-27b"],
      "retired": ["llama-3.3-70b-versatile", "llama-3.1-8b-instant", "gemma2-9b-it", "qwen-qwq-32b", "qwen/qwen3-32b"]
    },
    "mistral": {
      "default": "mistral-small-latest",
      "suggested": ["mistral-small-latest", "mistral-large-latest", "ministral-8b-latest"],
      "retired": []
    }
  }
}
"""#
}
