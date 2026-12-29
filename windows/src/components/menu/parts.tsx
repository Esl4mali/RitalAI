import React from "react";
import { Check, ChevronDown, ChevronRight } from "lucide-react";
import { BOUNCE_EASING } from "../../lib/springs";

export interface Tile {
  id: string;
  label: string;
  icon: React.ReactNode;
  onClick: () => void;
}

/** Cells separated by hairlines, three to a row; the icons pop on one after the other. */
export const Grid: React.FC<{ tiles: Tile[]; motionSeconds: number; reducedMotion: boolean }> = ({
  tiles,
  motionSeconds,
  reducedMotion,
}) => {
  const clock = motionSeconds * 800;
  return (
    <div className="grid grid-cols-3 gap-px overflow-hidden rounded-[10px]" style={{ background: "var(--menu-line)" }}>
      {tiles.map((tile, i) => {
        // Long lists still finish together: later tiles stop queueing.
        const delay = `${Math.min(i, 8) * 0.05 * clock}ms`;
        return (
          <button
            key={tile.id}
            type="button"
            title={tile.label}
            onClick={tile.onClick}
            className="menu-cell h-[54px] min-w-0 flex flex-col items-center justify-center gap-1 text-[var(--menu-tile)]"
          >
            <span
              className="inline-flex"
              style={
                reducedMotion
                  ? undefined
                  : {
                      animation: `tile-grow ${0.6 * clock}ms ${BOUNCE_EASING} ${delay} backwards, tile-show ${0.2 * clock}ms linear ${delay} backwards`,
                    }
              }
            >
              {tile.icon}
            </span>
            <span className="max-w-full truncate px-1 text-[10.5px] leading-tight">{tile.label}</span>
          </button>
        );
      })}
      {Array.from({ length: (3 - (tiles.length % 3)) % 3 }, (_, i) => (
        <div key={i} className="h-[54px]" style={{ background: "var(--menu-bg)" }} />
      ))}
    </div>
  );
};

export const Segment: React.FC<{
  labels: string[];
  selected?: number;
  height?: number;
  fontSize?: number;
  onPick: (index: number) => void;
}> = ({ labels, selected = -1, height = 34, fontSize = 11.5, onPick }) => (
  <div className="flex gap-px overflow-hidden rounded-[10px]" style={{ background: "var(--menu-line)" }}>
    {labels.map((label, i) => (
      <button
        key={`${i}-${label}`}
        type="button"
        aria-pressed={i === selected}
        onClick={() => onPick(i)}
        className={`menu-cell flex-1 min-w-0 truncate px-1 text-center ${i === selected ? "menu-cell-on" : ""}`}
        style={{ height, fontSize }}
      >
        {label}
      </button>
    ))}
  </div>
);

export const HeaderButton: React.FC<{
  label: string;
  onClick: () => void;
  pressed?: boolean;
  children: React.ReactNode;
}> = ({ label, onClick, pressed, children }) => (
  <button
    type="button"
    aria-label={label}
    aria-pressed={pressed}
    title={label}
    onClick={onClick}
    className="menu-tap w-7 h-8 shrink-0 flex items-center justify-center rounded-lg"
    style={{ color: pressed ? "var(--accent-text)" : "var(--menu-muted)" }}
  >
    {children}
  </button>
);

export const Header: React.FC<{
  title: string;
  onBack: () => void;
  rtl: boolean;
  children?: React.ReactNode;
}> = ({ title, onBack, rtl, children }) => (
  <div>
    <div className="flex items-center h-[37px]">
      <button
        type="button"
        onClick={onBack}
        className="menu-tap flex-1 min-w-0 h-8 flex items-center gap-[5px] rounded-lg px-1 text-[var(--menu-muted)]"
      >
        <ChevronRight size={18} className={rtl ? "shrink-0" : "shrink-0 rotate-180"} />
        <span className="truncate text-[12px]">{title}</span>
      </button>
      {children}
    </div>
    <div className="h-px" style={{ background: "var(--menu-line)" }} />
  </div>
);

export const FootButton: React.FC<{ icon: React.ReactNode; label: string; onClick: () => void }> = ({
  icon,
  label,
  onClick,
}) => (
  <button
    type="button"
    title={label}
    onClick={onClick}
    className="menu-cell flex-1 min-w-0 h-9 flex items-center justify-center gap-1.5 text-[11.5px]"
  >
    <span className="shrink-0">{icon}</span>
    <span className="truncate">{label}</span>
    <ChevronDown size={15} className="shrink-0" />
  </button>
);

/** Choices unfold inside the card: rows and a check mark, never a system menu. */
export function OptionList<T extends string>({
  options,
  selected,
  title,
  onPick,
}: {
  options: T[];
  selected: T | null;
  title: (option: T) => string;
  onPick: (option: T) => void;
}) {
  return (
    <div className="mt-2 max-h-[200px] overflow-y-auto rounded-[10px]">
      {options.map((option) => (
        <button
          key={option}
          type="button"
          aria-pressed={option === selected}
          onClick={() => onPick(option)}
          className="menu-tap w-full h-10 flex items-center justify-between px-3.5 text-[12.5px] text-[var(--menu-text)]"
          style={{ borderBottom: "1px solid var(--menu-line)" }}
        >
          <span className="truncate">{title(option)}</span>
          {option === selected && <Check size={16} />}
        </button>
      ))}
    </div>
  );
}

export const Working: React.FC = () => (
  <div className="flex justify-center p-3.5" role="status">
    <span className="w-[18px] h-[18px] rounded-full border-2 border-[var(--menu-muted)] border-t-transparent animate-spin motion-reduce:animate-none" />
  </div>
);
