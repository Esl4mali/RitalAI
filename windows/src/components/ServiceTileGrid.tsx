import React from "react";
import { motion, useReducedMotion } from "framer-motion";
import { MORPH_PRESS, MORPH_SNAP, morphTransition } from "../lib/motion";
import { ExpressiveServiceIcon } from "./ExpressiveServiceIcon";

export interface ServiceTileItem {
  id: string;
  label: string;
  iconId?: string;
  customIcon?: React.ReactNode;
  isSmart?: boolean;
  isActive?: boolean;
  onClick: () => void;
}

interface ServiceTileGridProps {
  items: ServiceTileItem[];
  columns?: 4 | 5;
  compact?: boolean;
  accentColor?: string;
}

export const ServiceTileGrid: React.FC<ServiceTileGridProps> = ({
  items,
  columns = 5,
  compact = false,
  accentColor = "var(--accent-primary)",
}) => {
  const reduced = Boolean(useReducedMotion());
  const gridColsClass = columns === 4 ? "grid-cols-4" : "grid-cols-5";

  const surfaceVariants = {
    rest: {
      y: 0,
      scale: 1,
      transition: morphTransition(MORPH_SNAP, reduced),
    },
    hover: {
      y: -2,
      scale: 1.02,
      transition: morphTransition(MORPH_SNAP, reduced),
    },
    tap: {
      y: 0,
      scale: 0.96,
      transition: morphTransition(MORPH_PRESS, reduced),
    },
  };

  return (
    <div className={`grid ${gridColsClass} ${compact ? "gap-1.5" : "gap-2"}`}>
      {items.map((item) => (
        <motion.button
          key={item.id}
          type="button"
          onClick={item.onClick}
          initial="rest"
          animate="rest"
          whileHover={reduced ? undefined : "hover"}
          whileTap={reduced ? undefined : "tap"}
          className={`group relative block p-0 bg-transparent border-0 cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)] select-none ${
            compact ? "h-[54px] rounded-[12px]" : "h-[68px] rounded-[15px]"
          }`}
          title={item.label}
        >
          {/* Inner visual surface carries hover/tap motion while outer hit target stays stationary */}
          <motion.span
            variants={reduced ? undefined : surfaceVariants}
            className={`tile-surface relative flex w-full h-full flex-col items-center justify-center rounded-[inherit] border transition-[background-color,border-color] duration-150 motion-reduce:transition-none ${
              compact ? "px-1 gap-1" : "px-1.5 gap-1.5"
            }`}
            style={{
              background: item.isActive ? "var(--control-bg-active)" : "var(--tile-bg)",
              borderColor:
                item.isActive || item.isSmart ? "var(--control-border-active)" : "var(--tile-border)",
              color: "var(--tile-icon)",
            }}
          >
            <span
              className="pointer-events-none absolute inset-0 rounded-[inherit] opacity-0 group-hover:opacity-100 transition-opacity duration-150"
              style={{
                background: "var(--tile-bg-hover)",
                boxShadow: "inset 0 0 0 1px var(--tile-border-hover)",
              }}
            />

            {item.isSmart && (
              <span
                className="pointer-events-none absolute top-1.5 end-1.5 w-1.5 h-1.5 rounded-full"
                style={{ background: accentColor }}
              />
            )}

            <span
              className={`relative z-10 flex items-center justify-center transition-transform duration-150 motion-reduce:transition-none ${
                reduced ? "" : "group-hover:scale-105"
              } ${compact ? "h-[19px]" : "h-[24px]"}`}
            >
              {item.customIcon ?? (
                <ExpressiveServiceIcon id={item.iconId ?? item.id} size={compact ? 17 : 21} />
              )}
            </span>

            <span
              className="relative z-10 max-w-full truncate font-medium leading-tight transition-colors duration-150 text-[11px]"
              style={{ color: item.isActive ? "var(--tile-label-hover)" : "var(--tile-label)" }}
            >
              <span className="group-hover:text-[var(--tile-label-hover)] transition-colors duration-150">
                {item.label}
              </span>
            </span>
          </motion.span>
        </motion.button>
      ))}
    </div>
  );
};
