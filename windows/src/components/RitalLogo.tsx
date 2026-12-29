import React from "react";

interface RitalLogoProps {
  size?: number;
  circular?: boolean;
  frameless?: boolean;
  /** The mark alone, for surfaces that are already the circle. */
  bare?: boolean;
  accentColor?: string;
  isDark?: boolean;
  className?: string;
}

export const LOGO_R_PATH =
  "M21 83 L21 31 Q21 17 35 17 L57 17 A22.5 22.5 0 0 1 58.2 61.9 C62 68 70 74 79 74 L79 83 C66 83 54 75 47.6 62 L39.8 62 L30.5 70 L30.5 83 Z M30.5 57.5 L30.5 31 Q30.5 26.5 35 26.5 L56 26.5 A13 13 0 0 1 56 52.5 L40.5 52.5 Q39 52.5 37.8 53.7 L31.8 58.5 Q30.5 59.3 30.5 57.5 Z";

export const RitalLogo: React.FC<RitalLogoProps> = ({
  size = 40,
  circular = false,
  frameless = false,
  bare = false,
  accentColor = "var(--accent-text, #22D3EE)",
  isDark,
  className = "",
}) => {
  const bgFill =
    isDark === undefined
      ? "var(--logo-bg, #000000)"
      : isDark
        ? "#000000"
        : "#FFFFFF";
  const borderStroke =
    isDark === undefined
      ? "var(--logo-border, rgba(255,255,255,0.14))"
      : isDark
        ? "rgba(255,255,255,0.14)"
        : "rgba(15,23,42,0.12)";

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      fill="none"
      shapeRendering="geometricPrecision"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      aria-label="RitalAI"
    >
      {bare ? null : circular ? (
        frameless ? (
          <circle cx="50" cy="50" r="50" fill={bgFill} />
        ) : (
          <circle
            cx="50"
            cy="50"
            r="48"
            fill={bgFill}
            stroke={borderStroke}
            strokeWidth="2"
          />
        )
      ) : (
        <rect
          x="1"
          y="1"
          width="98"
          height="98"
          rx="22"
          fill={bgFill}
          stroke={frameless ? "none" : borderStroke}
          strokeWidth={frameless ? 0 : 2}
        />
      )}

      {/* Centered, slightly smaller with bolder weight & comfortable padding */}
      <g transform={`translate(50 50) scale(${bare ? 0.69 : circular ? 0.85 : 0.90}) translate(-50 -50)`}>
        <path
          d={LOGO_R_PATH}
          fill={accentColor}
          stroke={accentColor}
          strokeWidth="3"
          strokeLinejoin="round"
          fillRule="evenodd"
          clipRule="evenodd"
        />
        {/* 3 compact AI stars (center slightly larger, tighter inside bowl) */}
        <path
          d="M41 36.0 Q41.84 38.66 44.5 39.5 Q41.84 40.34 41 43.0 Q40.16 40.34 37.5 39.5 Q40.16 38.66 41 36.0 Z"
          fill={accentColor}
        />
        <path
          d="M50 34.6 Q51.18 38.32 54.9 39.5 Q51.18 40.68 50 44.4 Q48.82 40.68 45.1 39.5 Q48.82 38.32 50 34.6 Z"
          fill={accentColor}
        />
        <path
          d="M59 36.0 Q59.84 38.66 62.5 39.5 Q59.84 40.34 59 43.0 Q58.16 40.34 55.5 39.5 Q58.16 38.66 59 36.0 Z"
          fill={accentColor}
        />
      </g>
    </svg>
  );
};
