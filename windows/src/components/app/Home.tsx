import React, { useState } from "react";
import {
  ChevronDown,
  History,
  MessageCircleQuestion,
  Settings,
} from "lucide-react";
import { RitalLogo } from "../RitalLogo";
import { ExpressiveServiceIcon } from "../ExpressiveServiceIcon";
import { useStrings } from "../../lib/i18n";
import type { AppSettings, WritingAction } from "../../types/rital";

export type Tool = WritingAction | "ask";

/** Android's home order. */
const CARDS: { id: Tool | "history"; ar: string; en: string }[] = [
  { id: "fixGrammar", ar: "صحّح الأخطاء الإملائية والنحوية", en: "Find and correct typos and grammar" },
  { id: "translate", ar: "ترجم النص للغة تانية", en: "Translate the text into another language" },
  { id: "smartReply", ar: "اكتب رد على رسالة", en: "Generate a response to a message" },
  { id: "rewrite", ar: "أعد صياغة النص بأسلوب أفضل", en: "Rewrite text in a better way" },
  { id: "ask", ar: "اطلب أي حاجة من الذكاء الاصطناعي", en: "Make a request to the AI" },
  { id: "expand", ar: "خلّي النص أطول وأكثر تفصيلًا", en: "Make text longer and more detailed" },
  { id: "paraphrase", ar: "غيّر تركيب الجمل بنفس المعنى", en: "Change the sentence structure" },
  { id: "summarize", ar: "لخّص نص طويل في سطور", en: "Condense a longer piece of writing" },
  { id: "explain", ar: "اشرح النص ببساطة", en: "Explain the text simply" },
  { id: "toneChange", ar: "غيّر نبرة الكلام", en: "Change the tone" },
  { id: "history", ar: "ارجع للي عملته قبل كده", en: "See what you did before" },
];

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
  const running = settings.showFloatingBubble;
  const disabled = new Set<string>(settings.disabledServices ?? []);
  const steps = ar
    ? [
        "فعّل الأيقونة العائمة من حالة الخدمة.",
        "حدّد نص في أي برنامج، أو اسحب الأيقونة على فقرة.",
        "اضغط على الأيقونة واختار المطلوب من القايمة.",
        "انسخ النتيجة أو استبدل بيها النص.",
      ]
    : [
        "Turn the floating icon on from the service status.",
        "Select text in any program, or drag the icon onto a paragraph.",
        "Click the icon and pick what you need from the menu.",
        "Copy the result or replace the text with it.",
      ];

  return (
    <>
      <div className="flex-1 min-h-0 overflow-y-auto p-4 flex flex-col gap-3.5">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <RitalLogo size={32} />
            <h1 className="m-0 text-[28px] font-bold">RitalAI</h1>
          </div>
          <button type="button" aria-label={t.common.settings} title={t.common.settings} onClick={onSettings} className="app-tap w-11 h-11 rounded-2xl flex items-center justify-center bg-[var(--surface-elevated)]">
            <Settings size={20} />
          </button>
        </div>

        <div className="app-card rounded-2xl p-3.5 shrink-0">
          <div className="flex items-center justify-between">
            <span className="text-[13px] text-[var(--text-muted)]">{ar ? "حالة الخدمة" : "Service status"}</span>
            <span className="flex items-center gap-1.5">
              <span className="w-[9px] h-[9px] rounded-full" style={{ background: running ? "var(--status-success)" : "var(--status-warning)" }} />
              <span className="text-[16px] font-bold">{running ? (ar ? "شغالة" : "Running") : ar ? "متوقفة" : "Stopped"}</span>
            </span>
          </div>
          <div className="h-px my-2.5 bg-[var(--surface-border)]" />
          <button type="button" onClick={onToggleIcon} className="app-tap w-full text-[14px] font-bold" style={{ color: "#1A73E8" }}>
            {running ? (ar ? "إيقاف الأيقونة العائمة" : "Turn the floating icon off") : ar ? "تفعيل" : "Turn on"}
          </button>
        </div>

        <div className="app-card rounded-2xl shrink-0">
          <button type="button" aria-expanded={showHow} onClick={() => setShowHow((v) => !v)} className="app-tap w-full flex items-center justify-between p-3.5 text-[14px] font-bold">
            <span>{ar ? "إزاي بيشتغل" : "How it works"}</span>
            <ChevronDown size={18} className={showHow ? "rotate-180" : ""} />
          </button>
          {showHow && (
            <ol className="m-0 list-none px-3.5 pb-3.5 space-y-1.5 text-[13px] text-[var(--text-muted)]">
              {steps.map((step, i) => (
                <li key={step}>{(i + 1).toLocaleString(ar ? "ar-EG" : "en")}. {step}</li>
              ))}
            </ol>
          )}
        </div>

        <div className="grid grid-cols-3 gap-[9px]">
          {CARDS.filter((c) => !disabled.has(c.id)).map((card) => (
            <button
              key={card.id}
              type="button"
              onClick={() => (card.id === "history" ? onHistory() : onTool(card.id))}
              className="app-tap min-h-[104px] rounded-2xl bg-[var(--surface-elevated)] p-2.5 flex flex-col items-start gap-1 text-start"
            >
              {card.id === "history" ? (
                <History size={19} />
              ) : card.id === "ask" ? (
                <MessageCircleQuestion size={19} />
              ) : (
                <ExpressiveServiceIcon id={card.id} size={19} />
              )}
              <span className="text-[12.5px] font-bold leading-tight">
                {card.id === "history" ? t.common.history : toolTitle(settings, card.id)}
              </span>
              <span className="text-[10.5px] leading-[15px] line-clamp-2 text-[var(--text-muted)]">{ar ? card.ar : card.en}</span>
            </button>
          ))}
        </div>
      </div>

      <button type="button" onClick={onChat} className="app-tap shrink-0 mx-4 mb-3 h-[52px] rounded-[10px] bg-[var(--surface-elevated)] flex items-center justify-between px-4">
        <span className="text-[15px] text-[var(--text-muted)]">{ar ? "اسأل الذكاء الاصطناعي" : "Chat with AI"}</span>
        <MessageCircleQuestion size={24} />
      </button>
    </>
  );
};
