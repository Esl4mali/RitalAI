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

      {/* 1. Back/inner vertical right return */}
      <path d="M58 29H70V54L58 49Z" fill={accentColor} />
      <path d="M58 29H70V54L58 49Z" fill="#000000" fillOpacity="0.30" />

      {/* 2. Tucked lower diagonal return */}
      <path d="M41 53L58 44L70 54L49 62Z" fill={accentColor} />
      <path d="M41 53L58 44L70 54L49 62Z" fill="#000000" fillOpacity="0.42" />

      {/* 3. Front top horizontal ribbon fold */}
      <path d="M24 27L38 16H64L70 29H38Z" fill={accentColor} />
      <path d="M24 27L38 16H64L70 29H38Z" fill="#FFFFFF" fillOpacity="0.22" />

      {/* 4. Front vertical left stem */}
      <path d="M24 27L38 16V84H24Z" fill={accentColor} />
      <path d="M24 27L38 16V84H24Z" fill="#000000" fillOpacity="0.06" />

      {/* 5. Front diagonal bottom-right leg */}
      <path d="M41 53L52 46L78 84H61Z" fill={accentColor} />
      <path d="M41 53L52 46L78 84H61Z" fill="#FFFFFF" fillOpacity="0.12" />

      {/* 6. Crisp fold-seam shadow bevels at overlap corners */}
      <path d="M58 29H70V32.5H58Z" fill="#000000" fillOpacity="0.32" />
      <path d="M38 16V29H35.2V18.2Z" fill="#000000" fillOpacity="0.32" />
      <path d="M41 53L52 46L54.1 49.1L43.2 56.1Z" fill="#000000" fillOpacity="0.32" />
    </svg>
  );
};
