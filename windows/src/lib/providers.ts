import { useEffect, useState } from "react";
import { AIProvider, AppSettings, Catalog } from "../types/rital";
import { getCatalog, onEvent } from "./tauri";

export interface ProviderMeta {
  id: AIProvider;
  displayName: string;
  apiKeyUrl: string | null;
  requiresApiKey: boolean;
  brandColor: string;
}

export const PROVIDERS: ProviderMeta[] = [
  {
    id: "auto",
    displayName: "Automatic (free)",
    apiKeyUrl: null,
    requiresApiKey: false,
    brandColor: "#22D3EE",
  },
  {
    id: "gemini",
    displayName: "Google Gemini",
    apiKeyUrl: "https://aistudio.google.com/apikey",
    requiresApiKey: true,
    brandColor: "#4285F4",
  },
  {
    id: "openai",
    displayName: "OpenAI",
    apiKeyUrl: "https://platform.openai.com/api-keys",
    requiresApiKey: true,
    brandColor: "#10A37F",
  },
  {
    id: "anthropic",
    displayName: "Anthropic Claude",
    apiKeyUrl: "https://console.anthropic.com/settings/keys",
    requiresApiKey: true,
    brandColor: "#D97757",
  },
  {
    id: "openrouter",
    displayName: "OpenRouter",
    apiKeyUrl: "https://openrouter.ai/keys",
    requiresApiKey: true,
    brandColor: "#6366F1",
  },
  {
    id: "deepseek",
    displayName: "DeepSeek",
    apiKeyUrl: "https://platform.deepseek.com/api_keys",
    requiresApiKey: true,
    brandColor: "#3B82F6",
  },
  {
    id: "xai",
    displayName: "xAI (Grok)",
    apiKeyUrl: "https://console.x.ai",
    requiresApiKey: true,
    brandColor: "#E5E7EB",
  },
  {
    id: "groq",
    displayName: "Groq",
    apiKeyUrl: "https://console.groq.com/keys",
    requiresApiKey: true,
    brandColor: "#F97316",
  },
  {
    id: "mistral",
    displayName: "Mistral AI",
    apiKeyUrl: "https://console.mistral.ai/api-keys",
    requiresApiKey: true,
    brandColor: "#FA520F",
  },
  {
    id: "ollama",
    displayName: "Ollama (Local)",
    apiKeyUrl: "https://ollama.com/download",
    requiresApiKey: false,
    brandColor: "#E2E8F0",
  },
  {
    id: "custom",
    displayName: "Custom API",
    apiKeyUrl: null,
    requiresApiKey: false,
    brandColor: "#22D3EE",
  },
];

export function getProviderMeta(id: AIProvider): ProviderMeta {
  return PROVIDERS.find((p) => p.id === id) ?? PROVIDERS[0];
}

export function providerName(id: AIProvider, ar: boolean): string {
  if (id === "auto") return ar ? "تلقائي (مجاني)" : "Automatic (free)";
  return getProviderMeta(id).displayName;
}

/** What the next AI request will use, for labels. */
export function activeModelLabel(settings: AppSettings, catalog: Catalog): string {
  const profile = settings.savedModels.find((m) => m.id === settings.activeSavedModelId);
  if (profile) return profile.name;
  const provider = settings.selectedProvider;
  const name = providerName(provider, settings.uiLanguage === "ar");
  if (provider === "auto") return name;
  const entry = catalog.providers[provider];
  const chosen = settings.modelByProvider[provider]?.trim() ?? "";
  if (chosen && !entry?.retired.includes(chosen)) return chosen;
  return entry?.default || name;
}

/** Model ids live in catalog/models.json; Rust owns the bundled copy and its daily refresh. */
export function useCatalog(): Catalog {
  const [catalog, setCatalog] = useState<Catalog>({ updated: "", providers: {} });
  useEffect(() => {
    const load = () => {
      getCatalog().then(setCatalog).catch(() => {});
    };
    load();
    const sub = onEvent("rital://catalog-updated", load);
    return () => {
      sub.then((off) => off());
    };
  }, []);
  return catalog;
}
