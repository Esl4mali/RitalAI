import React from "react";
import {
  BookOpen,
  CornerDownLeft,
  Globe,
  HelpCircle,
  LayoutGrid,
  MessageSquareReply,
  Quote,
  Sparkles,
  Wand2,
} from "lucide-react";

interface ExpressiveServiceIconProps {
  id: string;
  size?: number;
  className?: string;
}

export const ExpressiveServiceIcon: React.FC<ExpressiveServiceIconProps> = ({
  id,
  size = 20,
  className = "",
}) => {
  if (id === "translate") {
    return (
      <div
        dir="ltr"
        className={`relative inline-flex items-center justify-center ${className}`}
        style={{ width: size + 4, height: size + 2 }}
      >
        <span
          className="font-bold leading-none select-none"
          style={{ fontSize: size * 0.78, transform: "translate(-4px, -3px)" }}
        >
          ع
        </span>
        <span
          className="font-bold leading-none select-none opacity-92"
          style={{ fontSize: size * 0.66, transform: "translate(4px, 4px)" }}
        >
          A
        </span>
      </div>
    );
  }

  switch (id) {
    case "fixGrammar":
      return (
        <svg
          width={size}
          height={size}
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.9"
          strokeLinecap="round"
          strokeLinejoin="round"
          className={className}
        >
          <path d="M12 4a6.5 6.5 0 0 1 6.2 4.6" />
          <path d="M18.6 5.2l-.4 3.4-3.3-.9" />
          <path d="M12 17a6.5 6.5 0 0 1-6.2-4.6" />
          <path d="M5.4 15.8l.4-3.4 3.3.9" />
          <line x1="16.8" y1="15.3" x2="20" y2="18.5" />
        </svg>
      );
    case "rewrite":
      return (
        <svg
          width={size}
          height={size}
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.9"
          strokeLinecap="round"
          strokeLinejoin="round"
          className={className}
        >
          <path d="M4 9.5V8a2 2 0 0 1 2-2h11" />
          <path d="M14.5 3.5L17 6l-2.5 2.5" />
          <path d="M20 14.5V16a2 2 0 0 1-2 2H7" />
          <path d="M9.5 20.5L7 18l2.5-2.5" />
          <line x1="9" y1="10.5" x2="15" y2="10.5" />
          <line x1="9" y1="13.5" x2="13.5" y2="13.5" />
        </svg>
      );
    case "summarize":
      return (
        <svg
          width={size}
          height={size}
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="2"
          strokeLinecap="round"
          strokeLinejoin="round"
          className={className}
        >
          <polyline points="6 7 10.5 12 6 17" />
          <polyline points="18 7 13.5 12 18 17" />
        </svg>
      );
    case "expand":
      return <BookOpen size={size} strokeWidth={1.85} className={className} />;
    case "explain":
      return <HelpCircle size={size} strokeWidth={1.85} className={className} />;
    case "askAI":
      return <CornerDownLeft size={size} strokeWidth={1.9} className={className} />;
    case "paraphrase":
      return <Quote size={size} strokeWidth={1.9} className={className} />;
    case "smartReply":
      return <MessageSquareReply size={size} strokeWidth={1.85} className={className} />;
    case "toneChange":
    case "custom":
      return (
        <svg width={size} height={size} viewBox="0 0 24 24" className={className}>
          <path
            fill="#FACC15"
            d="M12 2C6.48 2 2 6.03 2 11c0 3.04 1.88 5.2 4.65 5.65.94.15 1.35.72 1.35 1.48 0 1.43.82 2.87 2.88 2.87C16.82 21 22 16.52 22 11c0-4.97-4.48-9-10-9z"
          />
          <circle cx="7.5" cy="11" r="1.5" fill="#EF4444" />
          <circle cx="10.2" cy="7.2" r="1.5" fill="#3B82F6" />
          <circle cx="15" cy="7.5" r="1.5" fill="#22C55E" />
          <circle cx="17.2" cy="11.5" r="1.5" fill="#A855F7" />
          <circle cx="13.5" cy="15.8" r="1.4" fill="#1E1F22" />
        </svg>
      );
    case "dictionary":
      return <BookOpen size={size} strokeWidth={1.85} className={className} />;
    case "wikipedia":
      return <Globe size={size} strokeWidth={1.85} className={className} />;
    case "smart":
      return <Wand2 size={size} strokeWidth={1.85} className={className} />;
    case "more":
      return <LayoutGrid size={size} strokeWidth={1.85} className={className} />;
    default:
      return <Sparkles size={size} strokeWidth={1.85} className={className} />;
  }
};
