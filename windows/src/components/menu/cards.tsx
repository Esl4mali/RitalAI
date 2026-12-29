import React from "react";
import { motion } from "framer-motion";
import { Check, Copy } from "lucide-react";
import { useStrings } from "../../lib/i18n";
import { MORPH_PRESS } from "../../lib/motion";
import type { AppLanguage, DictionaryResult, SmartContextDetection } from "../../types/rital";

const focusRing = "outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

/** The smart converter's card: every value copies itself. */
export const SmartCard: React.FC<{
  effectiveSmartCtx: SmartContextDetection;
  lang: AppLanguage;
  copiedKey: string | null;
  reducedMotion: boolean;
  onCopy: (key: string, value: string) => unknown;
}> = ({ effectiveSmartCtx, lang, copiedKey, reducedMotion, onCopy }) => {
  const t = useStrings(lang);
  const CopyIconSwap = ({ copied, size }: { copied: boolean; reducedMotion?: boolean; size: number }) =>
    copied ? <Check size={size} style={{ color: "var(--status-success)" }} /> : <Copy size={size} />;
  const renderSmartChipButton = (copyKey: string, value: string, content: React.ReactNode, extraClass = "") => {
    const isCopied = copiedKey === copyKey;
    return (
      <motion.button
        key={copyKey}
        type="button"
        whileTap={reducedMotion ? undefined : { scale: 0.96, transition: MORPH_PRESS }}
        onClick={() => void onCopy(copyKey, value)}
        title={`${t.common.copy}: ${value}`}
        className={`group flex items-center justify-between gap-1.5 px-2 py-1 rounded-lg bg-[var(--tile-bg)] hover:bg-[var(--tile-bg-hover)] border border-[var(--tile-border)] hover:border-[var(--tile-border-hover)] text-start cursor-pointer transition-[background-color,border-color] duration-150 ${focusRing} ${extraClass}`}
      >
        <span className="min-w-0 truncate">{content}</span>
        <span className="shrink-0 opacity-70 group-hover:opacity-100">
          <CopyIconSwap copied={isCopied} reducedMotion={reducedMotion} size={11} />
        </span>
      </motion.button>
    );
  };

  const renderSmartCard = () => {
    const kind = effectiveSmartCtx.kind;
    return (
      <div className="rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-1.5">
        {kind.type === "hexColor" ? (
          <div className="flex items-center gap-3">
            <div
              className="w-11 h-11 rounded-[10px] border border-[var(--control-border)] shrink-0"
              style={{ backgroundColor: kind.hex }}
            />
            <div className="flex-1 min-w-0 space-y-1 text-[11px] font-mono" dir="ltr">
              {renderSmartChipButton("hex", kind.hex, <span className="font-bold text-[12.5px]">{kind.hex}</span>, "w-full")}
              <div className="grid grid-cols-2 gap-1">
                {renderSmartChipButton("rgb", effectiveSmartCtx.subtitle, <span className="text-[var(--text-secondary)]">{effectiveSmartCtx.subtitle}</span>)}
                {renderSmartChipButton("hsl", kind.hslText, <span className="text-[var(--text-muted)]">{kind.hslText}</span>)}
              </div>
            </div>
          </div>
        ) : kind.type === "currency" ? (
          <div className="space-y-1.5" dir="ltr">
            <div className="text-[12.5px] font-bold">{kind.sourceFormatted}</div>
            <div className="grid grid-cols-2 gap-1.5">
              {kind.conversions.map((c) =>
                renderSmartChipButton(
                  `curr-${c.code}`,
                  c.formatted,
                  <span className="text-[11.5px] font-semibold tabular-nums">{c.formatted}</span>
                )
              )}
            </div>
          </div>
        ) : kind.type === "unitConversion" ? (
          <div className="flex items-center justify-between gap-2 text-[13px]" dir="ltr">
            <div className="flex items-center gap-2 min-w-0">
              <span className="text-[var(--text-secondary)]">{kind.sourceFormatted}</span>
              <span style={{ color: "var(--accent-text)" }}>→</span>
            </div>
            {renderSmartChipButton(
              "unit",
              kind.targetFormatted,
              <span className="font-bold tabular-nums">{kind.targetFormatted}</span>
            )}
          </div>
        ) : kind.type === "mathResult" ? (
          <div className="space-y-1" dir="ltr">
            <div className="text-[11px] font-mono text-[var(--text-secondary)]">{kind.expression}</div>
            {renderSmartChipButton(
              "math",
              kind.result,
              <span className="text-[16px] font-bold tabular-nums">= {kind.result}</span>,
              "w-full"
            )}
          </div>
        ) : (
          <pre
            dir="ltr"
            className="m-0 max-h-[120px] overflow-auto text-[11px] font-mono selectable whitespace-pre-wrap"
          >
            {kind.pretty}
          </pre>
        )}
      </div>
    );
  };

  return renderSmartCard();
};

export const DictionaryCard: React.FC<{ dictResult: DictionaryResult; synonymsLabel: string }> = ({
  dictResult,
  synonymsLabel,
}) => (
  <div className="max-h-[220px] overflow-y-auto rounded-[var(--card-radius)] p-2.5 bg-[var(--surface-card)] border border-[var(--surface-border)] space-y-2 text-[12px]">
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-bold text-[14px] selectable" dir="auto">
                        {dictResult.word}
                      </span>
                      <span className="text-[11px] px-2 py-0.5 rounded-full bg-[var(--tile-bg)] text-[var(--text-secondary)]">
                        {dictResult.sourceName}
                      </span>
                    </div>
                    {dictResult.phonetic && (
                      <div className="text-[11px] text-[var(--text-muted)]">{dictResult.phonetic}</div>
                    )}
                    {dictResult.summaryText && (
                      <div dir="auto" className="leading-relaxed selectable">
                        {dictResult.summaryText}
                      </div>
                    )}
                    {dictResult.entries.map((entry, idx) => (
                      <div key={idx} className="space-y-1 pt-1 border-t border-[var(--surface-border)]">
                        {entry.partOfSpeech && (
                          <div className="text-[11px] font-bold uppercase" style={{ color: "var(--accent-text)" }}>
                            {entry.partOfSpeech}
                          </div>
                        )}
                        {entry.definitions.map((def, di) => (
                          <div key={di} dir="auto" className="leading-relaxed selectable">
                            {di + 1}. {def}
                          </div>
                        ))}
                        {entry.synonyms.length > 0 && (
                          <div className="flex flex-wrap gap-1 pt-0.5">
                            <span className="text-[11px] text-[var(--text-muted)]">{synonymsLabel}:</span>
                            {entry.synonyms.slice(0, 6).map((syn) => (
                              <span key={syn} className="text-[11px] px-1.5 py-0.5 rounded-full bg-[var(--tile-bg)]">
                                {syn}
                              </span>
                            ))}
                          </div>
                        )}
                      </div>
                    ))}
                  </div>
);
