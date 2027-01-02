use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AIProvider {
    /// "Automatic (free)": keyless, used only after the user agreed to the free source.
    Auto,
    Gemini,
    Openai,
    Anthropic,
    Openrouter,
    Deepseek,
    Xai,
    Groq,
    Mistral,
    Ollama,
    Custom,
}

impl AIProvider {
    pub fn default_base_url(self) -> &'static str {
        match self {
            // The free source's host is fixed in `catalog::auto_source_base_url`.
            AIProvider::Auto => "",
            AIProvider::Gemini => "https://generativelanguage.googleapis.com/v1beta",
            AIProvider::Openai => "https://api.openai.com/v1",
            AIProvider::Anthropic => "https://api.anthropic.com/v1",
            AIProvider::Openrouter => "https://openrouter.ai/api/v1",
            AIProvider::Deepseek => "https://api.deepseek.com/v1",
            AIProvider::Xai => "https://api.x.ai/v1",
            AIProvider::Groq => "https://api.groq.com/openai/v1",
            AIProvider::Mistral => "https://api.mistral.ai/v1",
            AIProvider::Ollama | AIProvider::Custom => "http://localhost:11434/v1",
        }
    }

    /// Id used in settings, the catalogue and the secure store. Matches the serde name.
    pub fn raw_id(self) -> &'static str {
        match self {
            AIProvider::Auto => "auto",
            AIProvider::Gemini => "gemini",
            AIProvider::Openai => "openai",
            AIProvider::Anthropic => "anthropic",
            AIProvider::Openrouter => "openrouter",
            AIProvider::Deepseek => "deepseek",
            AIProvider::Xai => "xai",
            AIProvider::Groq => "groq",
            AIProvider::Mistral => "mistral",
            AIProvider::Ollama => "ollama",
            AIProvider::Custom => "custom",
        }
    }

    pub fn requires_api_key(self) -> bool {
        !matches!(self, AIProvider::Auto | AIProvider::Ollama | AIProvider::Custom)
    }
}
