import React, { useEffect, useRef, useState } from "react";
import { Check, ChevronDown, ChevronLeft } from "lucide-react";
import { fieldDir } from "../../lib/themes";
import { VoiceButton } from "../menu/VoiceButton";

const ring = "outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[var(--accent-primary)]";

export const Caption: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <div className="px-1.5 pb-1.5 text-[12px] text-[var(--text-muted)]">{children}</div>
);

/** A rounded surface of rows separated by hairlines. */
export const Group: React.FC<{ caption?: string; children: React.ReactNode }> = ({ caption, children }) => (
  <section>
    {caption && <Caption>{caption}</Caption>}
    <div className="app-group">{children}</div>
  </section>
);

const rowClass = `w-full min-h-[52px] flex items-center gap-2.5 px-4 py-2 text-start border-0 bg-transparent text-[var(--text-primary)] cursor-pointer ${ring}`;

export const Switch: React.FC<{ on: boolean }> = ({ on }) => (
  <span
    aria-hidden="true"
    className="relative shrink-0 w-10 h-6 rounded-full transition-colors motion-reduce:transition-none"
    style={{ background: on ? "var(--accent-primary)" : "var(--surface-border)" }}
  >
    <span
      className="absolute top-[3px] w-[18px] h-[18px] rounded-full transition-all motion-reduce:transition-none"
      style={{
        insetInlineStart: on ? 19 : 3,
        background: on ? "var(--surface-card)" : "var(--text-muted)",
      }}
    />
  </span>
);

export const Toggle: React.FC<{ title: string; checked: boolean; onChange: (on: boolean) => void }> = ({
  title,
  checked,
  onChange,
}) => (
  <button type="button" role="switch" aria-checked={checked} onClick={() => onChange(!checked)} className={rowClass}>
    <span className="flex-1 text-[14px]">{title}</span>
    <Switch on={checked} />
  </button>
);

export const Nav: React.FC<{ title: string; value?: string; onClick: () => void }> = ({ title, value, onClick }) => (
  <button type="button" onClick={onClick} className={rowClass}>
    <span className="flex-1 text-[14px]">{title}</span>
    {value && <span className="max-w-[160px] truncate text-[12px] text-[var(--text-muted)]">{value}</span>}
    <ChevronLeft size={16} className="shrink-0 text-[var(--text-muted)] ltr:rotate-180" />
  </button>
);

export const Choice: React.FC<{ title: string; note: string; selected: boolean; onClick: () => void }> = ({
  title,
  note,
  selected,
  onClick,
}) => (
  <button type="button" aria-pressed={selected} onClick={onClick} className={rowClass}>
    <span className="flex-1 min-w-0">
      <span className="block text-[14px] truncate">{title}</span>
      <span className="block text-[11px] text-[var(--text-muted)] truncate">{note}</span>
    </span>
    {selected && <Check size={16} />}
  </button>
);

/** A row that unfolds its choices in place. With `search`, a field above them narrows a long list. */
export function Unfold<T extends string>({
  title,
  selected,
  options,
  open,
  label,
  onToggle,
  onPick,
  search,
}: {
  title: string;
  selected: T;
  options: T[];
  open: boolean;
  label: (option: T) => string;
  onToggle: () => void;
  onPick: (option: T) => void;
  search?: { hint: string; speakLabel: string; find: (options: T[], query: string) => T[] };
}) {
  const [query, setQuery] = useState("");
  useEffect(() => setQuery(""), [open]);
  const shown = open && search ? search.find(options, query) : options;
  return (
    <div>
      <button type="button" aria-expanded={open} onClick={onToggle} className={rowClass}>
        <span className="flex-1 text-[14px]">{title}</span>
        <span className="max-w-[160px] truncate text-[12px] text-[var(--text-muted)]">{label(selected)}</span>
        <ChevronDown size={16} className={`shrink-0 text-[var(--text-muted)] ${open ? "rotate-180" : ""}`} />
      </button>
      {open && search && (
        <MicField className="mx-4 mb-1.5" value={query} onChange={setQuery} hint={search.hint} speakLabel={search.speakLabel} />
      )}
      {open && (
        <div className="max-h-[240px] overflow-y-auto ps-3.5">
          {shown.map((option) => (
            <button
              key={option}
              type="button"
              aria-pressed={option === selected}
              onClick={() => onPick(option)}
              className={`${rowClass} min-h-10 text-[13px]`}
            >
              <span className="flex-1 truncate">{label(option)}</span>
              {option === selected && <Check size={16} />}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

/** Saves while dragging; the value shown is the stored one, which updates at once. */
export const Slide: React.FC<{
  title: string;
  value: number;
  min: number;
  max: number;
  step: number;
  label: (value: number) => string;
  onChange: (value: number) => void;
}> = ({ title, value, min, max, step, label, onChange }) => (
  <label className="min-h-[52px] flex items-center px-4">
    <span className="text-[14px]">{title}</span>
    <input
      type="range"
      min={min}
      max={max}
      step={step}
      value={value}
      onChange={(e) => onChange(Number(e.target.value))}
      className="flex-1 min-w-0 mx-2.5 accent-[var(--accent-primary)]"
    />
    <span className="w-11 text-[12px] text-[var(--text-muted)]">{label(value)}</span>
  </label>
);

export function Segmented<T extends string>({
  options,
  selected,
  label,
  onPick,
}: {
  options: T[];
  selected: T;
  label: (option: T) => string;
  onPick: (option: T) => void;
}) {
  return (
    <div className="m-2 flex gap-0.5 rounded-[11px] p-0.5" style={{ background: "var(--surface-border)" }}>
      {options.map((option) => (
        <button
          key={option}
          type="button"
          aria-pressed={option === selected}
          onClick={() => onPick(option)}
          className={`flex-1 h-8 rounded-[9px] border-0 text-[12px] cursor-pointer ${ring}`}
          style={{
            background: option === selected ? "var(--surface-card)" : "transparent",
            color: option === selected ? "var(--text-primary)" : "var(--text-muted)",
          }}
        >
          {label(option)}
        </button>
      ))}
    </div>
  );
}

/** A text field with a mic. Not for keys or addresses. */
export const MicField: React.FC<{
  value: string;
  onChange: (value: string) => void;
  hint: string;
  speakLabel: string;
  multiline?: boolean;
  className?: string;
}> = ({ value, onChange, hint, speakLabel, multiline, className = "" }) => {
  const field = useRef<HTMLInputElement & HTMLTextAreaElement>(null);
  const Tag = multiline ? "textarea" : "input";
  return (
    <div className={`app-field flex items-end gap-1 ps-3 pe-1 py-0.5 ${className}`}>
      <Tag
        ref={field}
        dir={fieldDir(value, hint)}
        value={value}
        rows={multiline ? 3 : undefined}
        placeholder={hint}
        aria-label={hint}
        onChange={(e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => onChange(e.target.value)}
        className="flex-1 min-w-0 resize-none border-0 bg-transparent outline-none py-2 text-[13px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)]"
      />
      <VoiceButton field={field} label={speakLabel} size={30} />
    </div>
  );
};
