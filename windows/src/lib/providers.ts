import { AIProvider } from "../types/rital";

export interface ProviderMeta {
  id: AIProvider;
  displayName: string;
  defaultBaseUrl: string;
  defaultModel: string;
  bestFreeDefaultModel: string;
  apiKeyUrl: string | null;
  requiresApiKey: boolean;
  suggestedModels: string[];
  brandColor: string;
}

export const PROVIDERS: ProviderMeta[] = [
  {
    id: "gemini",
    displayName: "Google Gemini",
    defaultBaseUrl: "https://generativelanguage.googleapis.com/v1beta",
    defaultModel: "gemini-2.5-flash",
    bestFreeDefaultModel: "gemini-2.5-flash",
    apiKeyUrl: "https://aistudio.google.com/apikey",
    requiresApiKey: true,
    suggestedModels: [
      "gemini-2.5-flash",
      "gemini-2.5-flash-lite",
      "gemini-2.5-pro",
      "gemini-2.0-flash",
    ],
    brandColor: "#4285F4",
  },
  {
    id: "openai",
    displayName: "OpenAI",
    defaultBaseUrl: "https://api.openai.com/v1",
    defaultModel: "gpt-4.1-mini",
    bestFreeDefaultModel: "gpt-4.1-mini",
    apiKeyUrl: "https://platform.openai.com/api-keys",
    requiresApiKey: true,
    suggestedModels: ["gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano", "gpt-4o-mini", "o4-mini"],
    brandColor: "#10A37F",
  },
  {
    id: "anthropic",
    displayName: "Anthropic Claude",
    defaultBaseUrl: "https://api.anthropic.com/v1",
    defaultModel: "claude-sonnet-4-5",
    bestFreeDefaultModel: "claude-haiku-4-5",
    apiKeyUrl: "https://console.anthropic.com/settings/keys",
    requiresApiKey: true,
    suggestedModels: ["claude-sonnet-4-5", "claude-haiku-4-5", "claude-opus-4-1"],
    brandColor: "#D97757",
  },
  {
    id: "openrouter",
    displayName: "OpenRouter",
    defaultBaseUrl: "https://openrouter.ai/api/v1",
    defaultModel: "google/gemini-2.0-flash-exp:free",
    bestFreeDefaultModel: "google/gemini-2.0-flash-exp:free",
    apiKeyUrl: "https://openrouter.ai/keys",
    requiresApiKey: true,
    suggestedModels: [
      "google/gemini-2.0-flash-exp:free",
      "meta-llama/llama-3.3-70b-instruct:free",
      "deepseek/deepseek-chat-v3-0324:free",
      "qwen/qwen3-235b-a22b:free",
    ],
    brandColor: "#6366F1",
  },
  {
    id: "deepseek",
    displayName: "DeepSeek",
    defaultBaseUrl: "https://api.deepseek.com/v1",
    defaultModel: "deepseek-chat",
    bestFreeDefaultModel: "deepseek-chat",
    apiKeyUrl: "https://platform.deepseek.com/api_keys",
    requiresApiKey: true,
    suggestedModels: ["deepseek-chat", "deepseek-reasoner"],
    brandColor: "#3B82F6",
  },
  {
    id: "xai",
    displayName: "xAI (Grok)",
    defaultBaseUrl: "https://api.x.ai/v1",
    defaultModel: "grok-3-mini",
    bestFreeDefaultModel: "grok-3-mini",
    apiKeyUrl: "https://console.x.ai",
    requiresApiKey: true,
    suggestedModels: ["grok-3", "grok-3-mini", "grok-2-latest"],
    brandColor: "#E5E7EB",
  },
  {
    id: "groq",
    displayName: "Groq",
    defaultBaseUrl: "https://api.groq.com/openai/v1",
    defaultModel: "llama-3.3-70b-versatile",
    bestFreeDefaultModel: "llama-3.3-70b-versatile",
    apiKeyUrl: "https://console.groq.com/keys",
    requiresApiKey: true,
    suggestedModels: [
      "llama-3.3-70b-versatile",
      "llama-3.1-8b-instant",
      "gemma2-9b-it",
      "qwen-qwq-32b",
    ],
    brandColor: "#F97316",
  },
  {
    id: "mistral",
    displayName: "Mistral AI",
    defaultBaseUrl: "https://api.mistral.ai/v1",
    defaultModel: "mistral-small-latest",
    bestFreeDefaultModel: "mistral-small-latest",
    apiKeyUrl: "https://console.mistral.ai/api-keys",
    requiresApiKey: true,
    suggestedModels: [
      "mistral-small-latest",
      "mistral-large-latest",
      "codestral-latest",
      "ministral-8b-latest",
    ],
    brandColor: "#FA520F",
  },
  {
    id: "ollama",
    displayName: "Ollama (Local)",
    defaultBaseUrl: "http://localhost:11434/v1",
    defaultModel: "llama3.3",
    bestFreeDefaultModel: "llama3.3",
    apiKeyUrl: "https://ollama.com/download",
    requiresApiKey: false,
    suggestedModels: ["llama3.3", "qwen3", "gemma3", "deepseek-r1"],
    brandColor: "#E2E8F0",
  },
  {
    id: "custom",
    displayName: "Custom API",
    defaultBaseUrl: "http://localhost:11434/v1",
    defaultModel: "llama3.3",
    bestFreeDefaultModel: "llama3.3",
    apiKeyUrl: null,
    requiresApiKey: false,
    suggestedModels: ["llama3.3", "qwen3", "deepseek-chat"],
    brandColor: "#22D3EE",
  },
];

export function getProviderMeta(id: AIProvider): ProviderMeta {
  return PROVIDERS.find((p) => p.id === id) ?? PROVIDERS[0];
}
