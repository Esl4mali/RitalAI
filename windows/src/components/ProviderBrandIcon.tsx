import React, { useId } from "react";
import { AIProvider } from "../types/rital";

interface ProviderBrandIconProps {
  provider: AIProvider;
  size?: number;
}

export const ProviderBrandIcon: React.FC<ProviderBrandIconProps> = ({ provider, size = 20 }) => {
  const gradId = useId();
  switch (provider) {
    case "auto":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#0E7490" />
          <path d="M12 5.5L13.6 10.4L18.5 12L13.6 13.6L12 18.5L10.4 13.6L5.5 12L10.4 10.4L12 5.5Z" fill="#FFFFFF" />
        </svg>
      );
    case "gemini":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <defs>
            <linearGradient id={gradId} x1="0" y1="0" x2="24" y2="24">
              <stop offset="0%" stopColor="#4285F4" />
              <stop offset="55%" stopColor="#8B5CF6" />
              <stop offset="100%" stopColor="#EC4899" />
            </linearGradient>
          </defs>
          <path d="M12 2C12 8.2 15.8 12 22 12C15.8 12 12 15.8 12 22C12 15.8 8.2 12 2 12C8.2 12 12 8.2 12 2Z" fill={`url(#${gradId})`} />
        </svg>
      );
    case "openai":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#10A37F" />
          <path
            d="M12 6.8L16.5 9.4V14.6L12 17.2L7.5 14.6V9.4L12 6.8Z"
            stroke="#FFFFFF"
            strokeWidth="1.7"
            strokeLinejoin="round"
          />
          <circle cx="12" cy="12" r="2" fill="#FFFFFF" />
        </svg>
      );
    case "anthropic":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#D97757" />
          <path d="M12 6.5L17 17.5H14.5L13.3 14.8H10.7L9.5 17.5H7L12 6.5ZM11.4 12.8H12.6L12 10.7L11.4 12.8Z" fill="#FFFFFF" />
        </svg>
      );
    case "openrouter":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#6366F1" />
          <path d="M6.5 12H13.5M13.5 12L17 8.5M13.5 12L17 15.5" stroke="#FFFFFF" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          <circle cx="17.5" cy="8.5" r="1.4" fill="#FFFFFF" />
          <circle cx="17.5" cy="15.5" r="1.4" fill="#FFFFFF" />
        </svg>
      );
    case "deepseek":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#2563EB" />
          <path d="M6 14C8.5 9.2 12 8.2 16 10.2C17.2 10.8 18 12 18 13C15.8 14.8 12.2 16.5 8 15.5C7 15.2 6.4 14.7 6 14Z" fill="#FFFFFF" />
          <circle cx="14.5" cy="11.5" r="1" fill="#2563EB" />
        </svg>
      );
    case "xai":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#18181B" stroke="#3F3F46" strokeWidth="1" />
          <path d="M7.5 16.5L16.5 7.5M10 7.5L16.5 16.5" stroke="#FFFFFF" strokeWidth="2" strokeLinecap="round" />
        </svg>
      );
    case "groq":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#F97316" />
          <path d="M13 6L7.5 13H12L11 18L16.5 11H12L13 6Z" fill="#FFFFFF" />
        </svg>
      );
    case "mistral":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#1E1B18" />
          <rect x="6" y="7" width="3" height="3" fill="#FACC15" />
          <rect x="15" y="7" width="3" height="3" fill="#FACC15" />
          <rect x="6" y="10.5" width="6" height="3" fill="#FB923C" />
          <rect x="12" y="10.5" width="6" height="3" fill="#FB923C" />
          <rect x="6" y="14" width="3" height="3" fill="#EF4444" />
          <rect x="10.5" y="14" width="3" height="3" fill="#EF4444" />
          <rect x="15" y="14" width="3" height="3" fill="#EF4444" />
        </svg>
      );
    case "ollama":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#F1F5F9" />
          <path d="M9 17V10.5C9 9 9.5 6.8 10.6 6.8C11.4 6.8 11.7 8 11.7 9H12.3C12.3 8 12.6 6.8 13.4 6.8C14.5 6.8 15 9 15 10.5V17" stroke="#0F172A" strokeWidth="1.7" strokeLinecap="round" />
          <circle cx="10.7" cy="12" r="0.9" fill="#0F172A" />
          <circle cx="13.3" cy="12" r="0.9" fill="#0F172A" />
        </svg>
      );
    default:
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="6" fill="#0891B2" />
          <path d="M8 12H16M12 8V16" stroke="#FFFFFF" strokeWidth="2.1" strokeLinecap="round" />
        </svg>
      );
  }
};
