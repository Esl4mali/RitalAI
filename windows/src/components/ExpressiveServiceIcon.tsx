import React from "react";
import {
  BookOpen,
  CheckCheck,
  Expand,
  FileText,
  Globe,
  HelpCircle,
  LayoutGrid,
  MessageSquareReply,
  PenLine,
  SlidersHorizontal,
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
  size = 18,
  className = "",
}) => {
  if (id === "translate") {
    return (
      <div className={`relative inline-flex items-center justify-center ${className}`} style={{ width: size + 8, height: size + 4 }}>
        <span
          className="font-bold leading-none select-none"
          style={{ fontSize: size * 0.62, transform: "translate(-3px, -3px)" }}
        >
          A
        </span>
        <span
          className="font-bold leading-none select-none opacity-90"
          style={{ fontSize: size * 0.72, transform: "translate(3px, 4px)" }}
        >
          ع
        </span>
      </div>
    );
  }
  switch (id) {
    case "fixGrammar":
      return <CheckCheck size={size} className={className} />;
    case "rewrite":
      return <PenLine size={size} className={className} />;
    case "summarize":
      return <FileText size={size} className={className} />;
    case "expand":
      return <Expand size={size} className={className} />;
    case "explain":
      return <HelpCircle size={size} className={className} />;
    case "smartReply":
      return <MessageSquareReply size={size} className={className} />;
    case "toneChange":
      return <SlidersHorizontal size={size} className={className} />;
    case "dictionary":
      return <BookOpen size={size} className={className} />;
    case "wikipedia":
      return <Globe size={size} className={className} />;
    case "smart":
      return <Wand2 size={size} className={className} />;
    case "more":
      return <LayoutGrid size={size} className={className} />;
    default:
      return <Sparkles size={size} className={className} />;
  }
};
