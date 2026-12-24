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
          <circle cx="50" cy="50" r="50" fill="#0E1420" />
        ) : (
          <circle cx="50" cy="50" r="48" fill="#0E1420" stroke="rgba(255,255,255,0.14)" strokeWidth="2" />
        )
      ) : (
        <rect
          x="4"
          y="4"
          width="92"
          height="92"
          rx="21"
          fill="#0E1420"
          stroke="rgba(255,255,255,0.12)"
          strokeWidth="2"
        />
      )}

      {/* Flat white geometric R */}
      <path
        fillRule="evenodd"
        clipRule="evenodd"
        d="M31 76V37H53C60.5 37 66 42.3 66 49.5C66 56.7 60.5 62 53 62H41.5V76H31ZM41.5 46V53.2H52C54.6 53.2 56.2 51.7 56.2 49.6C56.2 47.5 54.6 46 52 46H41.5Z"
        fill="#FFFFFF"
      />
      <path d="M47 59.5L57 59.5L69.5 76H58.8L47 59.5Z" fill="#FFFFFF" />

      {/* Cyan Maddah recitation wave (~) */}
      <path
        d="M31 28.5C35.5 22.5 42.5 22.5 47 26.5C51.5 30.5 58.5 30.5 63 24.5"
        stroke={accentColor}
        strokeWidth="5.2"
        strokeLinecap="round"
      />

      {/* 4-point AI spark */}
      <path
        d="M74 19L76.1 24.4L81.5 26.5L76.1 28.6L74 34L71.9 28.6L66.5 26.5L71.9 24.4L74 19Z"
        fill="#38BDF8"
      />
    </svg>
  );
};
