import React, { useState } from "react";
import {
  ChevronRight,
  Ellipsis,
  History,
  MessageCircleQuestion,
  Settings,
} from "lucide-react";
import { ExpressiveServiceIcon } from "../ExpressiveServiceIcon";
import { useStrings } from "../../lib/i18n";
import type { AppSettings, WritingAction } from "../../types/rital";

export type Tool = WritingAction | "ask";

/** Android's home order: translation first, and what follows MAIN_CARDS waits behind "More". */
const CARDS: { id: Tool | "history"; ar: string; en: string }[] = [
  { id: "translate", ar: "ترجم النص إلى لغة أخرى", en: "Translate the text into another language" },
  { id: "fixGrammar", ar: "صحّح الأخطاء الإملائية والنحوية", en: "Find and correct typos and grammar" },
  { id: "smartReply", ar: "اكتب رد على رسالة", en: "Generate a response to a message" },
  { id: "rewrite", ar: "أعد صياغة النص بأسلوب أفضل", en: "Rewrite text in a better way" },
  { id: "summarize", ar: "لخّص نص طويل في سطور", en: "Condense a longer piece of writing" },
  { id: "explain", ar: "اشرح النص ببساطة", en: "Explain the text simply" },
  { id: "toneChange", ar: "غيّر نبرة الكلام", en: "Change the tone" },
  { id: "expand", ar: "اجعل النص أطول وأكثر تفصيلًا", en: "Make text longer and more detailed" },
  { id: "ask", ar: "اطلب أي شيء من الذكاء الاصطناعي", en: "Make a request to the AI" },
  { id: "history", ar: "ارجع إلى ما عملته من قبل", en: "See what you did before" },
];

const MAIN_CARDS = CARDS.slice(0, 6).map((c) => c.id);

export function toolTitle(settings: AppSettings, tool: Tool): string {
  const t = useStrings(settings.uiLanguage);
  if (tool === "ask") return t.actions.ask;
  return settings.customServiceTitles?.[tool]?.trim() || t.actions[tool];
}

export const Home: React.FC<{
  settings: AppSettings;
  onTool: (tool: Tool) => void;
  onHistory: () => void;
  onSettings: () => void;
  onChat: () => void;
  onToggleIcon: () => void;
}> = ({ settings, onTool, onHistory, onSettings, onChat, onToggleIcon }) => {
  const ar = settings.uiLanguage === "ar";
  const t = useStrings(settings.uiLanguage);
  const [showHow, setShowHow] = useState(false);
  const [showMore, setShowMore] = useState(false);
  const running = settings.showFloatingBubble;
  const disabled = new Set<string>(settings.disabledServices ?? []);
  const steps = ar
    ? [
        "فعّل الأيقونة العائمة.",
        "اسحب الأيقونة فوق أي فقرة لتظهر القائمة.",
        "اضغط الأيقونة لتسأل أو تكتب.",
        `أو حدد نصًا واضغط ${settings.radialHotkey}.`,
      ]
    : [
        "Turn on the floating icon.",
        "Drag the icon onto a paragraph for the menu.",
        "Click the icon to ask or write.",
        `Or select text and press ${settings.radialHotkey}.`,
      ];

  const shown = CARDS.filter((c) => !disabled.has(c.id) && (showMore || MAIN_CARDS.includes(c.id)));

  return (
    <>
      <div className="flex-1 min-h-0 overflow-y-auto p-4 flex flex-col gap-3.5">
        <div className="flex items-center justify-between">
          <h1 className="m-0 text-[28px] font-bold">RitalAI</h1>
          <button type="button" aria-label={t.common.settings} title={t.common.settings} onClick={onSettings} className="app-tap w-11 h-11 rounded-2xl flex items-center justify-center bg-[var(--surface-elevated)]">
            <Settings size={22} />
          </button>
        </div>

        <div className="app-card rounded-2xl p-3.5 shrink-0">
          <div className="text-[13px] text-[var(--text-muted)]">{ar ? "حالة الخدمة" : "Service status"}</div>
          <div className="mt-2 flex items-center gap-2.5">
            <span className="w-[9px] h-[9px] rounded-full" style={{ background: running ? "var(--status-success)" : "var(--status-warning)" }} />
            <span className="text-[16px] font-bold">{running ? (ar ? "تعمل" : "Enabled") : ar ? "متوقفة" : "Disabled"}</span>
          </div>
          <div className="h-px my-2 bg-[var(--surface-border)]" />
          <button type="button" onClick={onToggleIcon} className="app-tap rounded-lg p-1.5 text-[14px] font-bold" style={{ color: "#1A73E8" }}>
            {running ? (ar ? "إيقاف الأيقونة العائمة" : "Turn off the floating icon") : ar ? "تفعيل" : "Enable"}
          </button>
        </div>

        <div className="rounded-2xl shrink-0 bg-[var(--surface-elevated)]">
          <button type="button" aria-expanded={showHow} onClick={() => setShowHow((v) => !v)} className="app-tap w-full min-h-[52px] flex items-center justify-between px-4 text-[14px] font-bold">
            <span>{ar ? "كيف يعمل" : "How it works"}</span>
            <ChevronRight size={18} className={showHow ? "rotate-90 text-[var(--text-muted)]" : "rtl:rotate-180 text-[var(--text-muted)]"} />
          </button>
          {showHow && (
            <ol className="m-0 list-none px-4 pb-3.5 text-[13px] leading-[23px] text-[var(--text-muted)]">
              {steps.map((step, i) => (
                <li key={step}>{(i + 1).toLocaleString(ar ? "ar-EG" : "en")}. {step}</li>
              ))}
            </ol>
          )}
        </div>

        <div className="grid grid-cols-3 gap-[9px]">
          {shown.map((card) => (
            <button
              key={card.id}
              type="button"
              onClick={() => (card.id === "history" ? onHistory() : onTool(card.id))}
              className={`app-tap ${card.id === "translate" ? "col-span-3 min-h-[92px]" : "min-h-[104px]"} rounded-2xl bg-[var(--surface-elevated)] p-2.5 flex flex-col items-start gap-1 text-start`}
            >
              {card.id === "history" ? (
                <History size={19} />
              ) : card.id === "ask" ? (
                <MessageCircleQuestion size={19} />
              ) : (
                <ExpressiveServiceIcon id={card.id} size={card.id === "translate" ? 26 : 19} />
              )}
              <span className={`font-bold leading-tight ${card.id === "translate" ? "text-[16px]" : "text-[12.5px]"}`}>
                {card.id === "history" ? t.common.history : toolTitle(settings, card.id)}
              </span>
              <span className="text-[10.5px] leading-[15px] line-clamp-2 text-[var(--text-muted)]">{ar ? card.ar : card.en}</span>
            </button>
          ))}
          <button type="button" aria-expanded={showMore} onClick={() => setShowMore((v) => !v)} className="app-tap min-h-[104px] rounded-2xl border border-[var(--surface-border)] flex flex-col items-center justify-center gap-1 text-[var(--text-muted)]">
            <Ellipsis size={19} />
            <span className="text-[12.5px] font-bold">{showMore ? t.actions.less : t.actions.more}</span>
          </button>
        </div>
      </div>

      <button type="button" onClick={onChat} className="app-tap shrink-0 mx-4 mb-3 h-[52px] rounded-[10px] bg-[var(--surface-elevated)] flex items-center gap-2.5 px-3.5">
        <MessageCircleQuestion size={24} className="text-[var(--text-muted)]" />
        <span className="text-[15px] text-[var(--text-muted)]">{ar ? "اسأل الذكاء الاصطناعي" : "Chat with AI"}</span>
      </button>
    </>
  );
};
