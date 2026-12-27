import React from "react";
import { motion, useReducedMotion } from "framer-motion";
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
  const reduced = useReducedMotion();
  const gridColsClass = columns === 4 ? "grid-cols-4" : "grid-cols-5";

  return (
    <div className={`grid ${gridColsClass} ${compact ? "gap-1.5" : "gap-2"}`}>
      {items.map((item, idx) => (
        <motion.button
          key={item.id}
          type="button"
          onClick={item.onClick}
          initial={reduced ? { opacity: 1 } : { opacity: 0, y: 8, scale: 0.91 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          transition={
            reduced
              ? { duration: 0.1 }
              : {
                  type: "spring",
                  stiffness: 430,
                  damping: 27,
                  delay: Math.min(idx, 10) * 0.025,
                }
          }
          whileHover={
            reduced
              ? undefined
              : {
                  y: -2,
                  scale: 1.038,
                  transition: { type: "spring", stiffness: 520, damping: 24 },
                }
          }
          whileTap={
            reduced
              ? undefined
              : {
                  scale: 0.935,
                  transition: { type: "spring", stiffness: 600, damping: 26 },
                }
          }
          className={`group relative flex flex-col items-center justify-center border cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)] select-none transition-colors duration-150 motion-reduce:transition-none ${
            compact ? "h-[54px] rounded-[12px] px-1 gap-1" : "h-[68px] rounded-[15px] px-1.5 gap-1.5"
          }`}
          style={{
            background: item.isActive ? `rgba(var(--accent-primary-rgb), 0.18)` : "var(--tile-bg)",
            borderColor:
              item.isActive || item.isSmart ? `rgba(var(--accent-primary-rgb), 0.48)` : "var(--tile-border)",
            color: "var(--tile-icon)",
          }}
          title={item.label}
        >
          {/* Hover surface overlay for silky fade without reflow */}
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
            className={`relative z-10 flex items-center justify-center transition-transform duration-150 ${
              reduced ? "" : "group-hover:scale-110"
            } ${compact ? "h-[19px]" : "h-[24px]"}`}
          >
            {item.customIcon ?? (
              <ExpressiveServiceIcon id={item.iconId ?? item.id} size={compact ? 17 : 21} />
            )}
          </span>

          <span
            className={`relative z-10 max-w-full truncate font-medium leading-tight transition-colors duration-150 ${
              compact ? "text-[10px]" : "text-[11px]"
            }`}
            style={{ color: item.isActive ? "var(--tile-label-hover)" : "var(--tile-label)" }}
          >
            <span className="group-hover:text-[var(--tile-label-hover)] transition-colors duration-150">
              {item.label}
            </span>
          </span>
        </motion.button>
      ))}
    </div>
  );
};
