import React, { useId } from "react";
import { TranslationEngine } from "../types/rital";

interface TranslationEngineIconProps {
  engine: TranslationEngine;
  size?: number;
}

export const TranslationEngineIcon: React.FC<TranslationEngineIconProps> = ({ engine, size = 18 }) => {
  const gradId = useId();
  switch (engine) {
    case "googleDirect":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="5.5" fill="#4285F4" />
          <text x="12" y="16" textAnchor="middle" fontSize="11.5" fontWeight="700" fill="#FFFFFF" fontFamily="system-ui">
            G
          </text>
        </svg>
      );
    case "myMemory":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="5.5" fill="#10B981" />
          <text x="12" y="15.8" textAnchor="middle" fontSize="11" fontWeight="700" fill="#FFFFFF" fontFamily="system-ui">
            M
          </text>
        </svg>
      );
    case "libreTranslate":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <rect x="2" y="2" width="20" height="20" rx="5.5" fill="#F59E0B" />
          <text x="12" y="15.8" textAnchor="middle" fontSize="11" fontWeight="700" fill="#FFFFFF" fontFamily="system-ui">
            L
          </text>
        </svg>
      );
    case "aiModel":
      return (
        <svg aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none">
          <defs>
            <linearGradient id={gradId} x1="0" y1="0" x2="24" y2="24">
              <stop offset="0%" stopColor="#22D3EE" />
              <stop offset="100%" stopColor="#6366F1" />
            </linearGradient>
          </defs>
          <rect x="2" y="2" width="20" height="20" rx="5.5" fill={`url(#${gradId})`} />
          <path d="M12 6L13.5 10.5L18 12L13.5 13.5L12 18L10.5 13.5L6 12L10.5 10.5L12 6Z" fill="#FFFFFF" />
        </svg>
      );
  }
};
