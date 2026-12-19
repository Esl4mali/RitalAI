import React from "react";
import { isArabicText } from "../lib/themes";

interface ObsidianSurfaceProps extends React.HTMLAttributes<HTMLDivElement> {
  streaming?: boolean;
  rounded?: string;
}

export const ObsidianSurface: React.FC<ObsidianSurfaceProps> = ({
  streaming = false,
  rounded = "rounded-2xl",
  className = "",
  children,
  ...rest
}) => {
  return (
    <div
      className={`obsidian-surface relative ${rounded} shadow-2xl ${streaming ? "aura-border-glow" : ""} ${className}`}
      {...rest}
    >
      {children}
    </div>
  );
};

export const AuraShimmer: React.FC<{ lines?: number }> = ({ lines = 3 }) => (
  <div className="space-y-2 py-2">
    {Array.from({ length: lines }).map((_, idx) => (
      <div
        key={idx}
        className="aura-shimmer h-3.5 rounded-full"
        style={{ width: idx === lines - 1 ? "64%" : "100%" }}
      />
    ))}
  </div>
);

export const AutoDirText: React.FC<{
  text: string;
  className?: string;
  fallbackDir?: "rtl" | "ltr";
}> = ({ text, className = "", fallbackDir = "rtl" }) => {
  const dir = text.trim() ? (isArabicText(text) ? "rtl" : "ltr") : fallbackDir;
  return (
    <div dir={dir} className={`whitespace-pre-wrap break-words selectable leading-relaxed ${dir === "rtl" ? "text-right" : "text-left"} ${className}`}>
      {text}
    </div>
  );
};
