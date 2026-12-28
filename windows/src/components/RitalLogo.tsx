import React from "react";

interface RitalLogoProps {
  size?: number;
  circular?: boolean;
  frameless?: boolean;
  accentColor?: string;
  isDark?: boolean;
  className?: string;
}

const LOGO_R_PATH =
  "M21 83 L21 31 Q21 17 35 17 L57 17 A22.5 22.5 0 0 1 58.2 61.9 C62 68 70 74 79 74 L79 83 C66 83 54 75 47.6 62 L39.8 62 L30.5 70 L30.5 83 Z M30.5 57.5 L30.5 31 Q30.5 26.5 35 26.5 L56 26.5 A13 13 0 0 1 56 52.5 L40.5 52.5 Q39 52.5 37.8 53.7 L31.8 58.5 Q30.5 59.3 30.5 57.5 Z";

export const RitalLogo: React.FC<RitalLogoProps> = ({
  size = 40,
  circular = false,
  frameless = false,
  accentColor = "var(--accent, #22D3EE)",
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
      {circular ? (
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
      <g transform="translate(50 50) scale(0.78) translate(-50 -50)">
        <path
          d={LOGO_R_PATH}
          fill={accentColor}
          stroke={accentColor}
          strokeWidth="3"
          strokeLinejoin="round"
          fillRule="evenodd"
          clipRule="evenodd"
        />
        {/* 3 AI stars (center slightly larger, compact inside bowl) */}
        <path
          d="M39.5 35.2 Q40.5 38.5 43.8 39.5 Q40.5 40.5 39.5 43.8 Q38.5 40.5 35.2 39.5 Q38.5 38.5 39.5 35.2 Z"
          fill={accentColor}
        />
        <path
          d="M50 33.7 Q51.4 38.1 55.8 39.5 Q51.4 40.9 50 45.3 Q48.6 40.9 44.2 39.5 Q48.6 38.1 50 33.7 Z"
          fill={accentColor}
        />
        <path
          d="M60.5 35.2 Q61.5 38.5 64.8 39.5 Q61.5 40.5 60.5 43.8 Q59.5 40.5 56.2 39.5 Q59.5 38.5 60.5 35.2 Z"
          fill={accentColor}
        />
      </g>
    </svg>
  );
};
