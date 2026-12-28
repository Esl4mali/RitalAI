import React from "react";

interface RitalLogoProps {
  size?: number;
  circular?: boolean;
  frameless?: boolean;
  accentColor?: string;
  className?: string;
}

export const RitalLogo: React.FC<RitalLogoProps> = ({
  size = 40,
  circular = false,
  frameless = false,
  accentColor = "#22D3EE",
  className = "",
}) => {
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
          <circle cx="50" cy="50" r="50" fill="#0B1120" />
        ) : (
          <circle cx="50" cy="50" r="48" fill="#0B1120" stroke="rgba(255,255,255,0.14)" strokeWidth="2" />
        )
      ) : (
        <rect
          width="100"
          height="100"
          rx="22"
          fill="#0B1120"
        />
      )}

      {/* 1. Primary Ribbon: Stem + Upper Arch with true optical counter (evenodd) */}
      <path
        fillRule="evenodd"
        clipRule="evenodd"
        d="M26.5 20H55C67.6 20 76 28 76 39C76 49.4 68.8 56 57.6 56H38.5V77.5C38.5 78.88 37.38 80 36 80H26.5C25.12 80 24 78.88 24 77.5V22.5C24 21.12 25.12 20 26.5 20ZM38.5 32.8H54.6C58.35 32.8 61.4 35.48 61.4 38.9C61.4 42.32 58.35 45 54.6 45H38.5Z"
        fill="#F1F5F9"
      />

      {/* 2. Secondary Ribbon: Folded Leg (6.5u horizontal / 7.5u stem negative-space crease) */}
      <path
        d="M46 62.5H61.5L75.4 76.9C76.5 78.1 75.7 80 74.1 80H61.2C60.4 80 59.6 79.6 59.1 79L46 62.5Z"
        fill={accentColor}
      />

      {/* 3. Subtle flat fold-depth bevel (pure flat shape, omitted at <= 20px tray sizes) */}
      {size > 20 && (
        <path
          d="M46 62.5H61.5L64.1 65.2H48.1L46 62.5Z"
          fill="#0B1120"
          fillOpacity="0.16"
        />
      )}
    </svg>
  );
};
