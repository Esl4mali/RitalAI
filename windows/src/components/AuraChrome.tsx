import React from "react";
import { useReducedMotion } from "framer-motion";
import { isArabicText } from "../lib/themes";

interface ObsidianSurfaceProps extends React.HTMLAttributes<HTMLDivElement> {
  streaming?: boolean;
  visible?: boolean;
  rounded?: string;
}

export const ObsidianSurface: React.FC<ObsidianSurfaceProps> = ({
  streaming = false,
  visible = true,
  rounded = "rounded-2xl",
  className = "",
  children,
  ...rest
}) => {
  const reducedMotion = Boolean(useReducedMotion());
  const glowClass = streaming
    ? reducedMotion
      ? "ring-1 ring-[var(--control-border-active)]"
      : visible
      ? "aura-border-glow"
      : "aura-border-glow aura-border-paused"
    : "";
  return (
    <div
      className={`obsidian-surface floating-surface relative ${rounded} shadow-[0_3px_7px_rgba(0,0,0,0.28)] ${glowClass} ${className}`}
      {...rest}
    >
      {children}
    </div>
  );
};

export const AuraShimmer: React.FC<{ lines?: number }> = ({ lines = 3 }) => {
  const reducedMotion = Boolean(useReducedMotion());
  return (
    <div className="space-y-2 py-2">
      {Array.from({ length: lines }).map((_, idx) => (
        <div
          key={idx}
          className={`h-3.5 rounded-full ${
            reducedMotion ? "bg-[var(--control-bg)] opacity-75" : "aura-shimmer motion-reduce:animate-none"
          }`}
          style={{ width: idx === lines - 1 ? "64%" : "100%" }}
        />
      ))}
    </div>
  );
};

export const AutoDirText: React.FC<{
  text: string;
  className?: string;
  fallbackDir?: "rtl" | "ltr";
}> = ({ text, className = "", fallbackDir = "rtl" }) => {
  const dir = text.trim() ? (isArabicText(text) ? "rtl" : "ltr") : fallbackDir;
  return (
    <div
      dir={dir}
      className={`whitespace-pre-wrap break-words selectable leading-relaxed ${
        dir === "rtl" ? "text-right" : "text-left"
      } ${className}`}
    >
      {text}
    </div>
  );
};
