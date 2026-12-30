import React, { useState } from "react";
import { ChevronDown, ChevronUp, Pencil, Trash2 } from "lucide-react";
import type { AppSettings } from "../../types/rital";
import {
  MENU_LIMIT,
  choicesOf,
  customPrompt,
  deleteTool,
  editTool,
  hasInstruction,
  isOff,
  keyOf,
  moveTool,
  placeOf,
  resetTools,
  setChoice,
  setPlace,
  titleOf,
  toolsIn,
  type Place,
} from "../../lib/popup/tools";
import { Group, MicField, Segmented, Toggle } from "./ui";

const PLACES: Place[] = ["menu", "more", "hidden"];
const button = "app-tap min-h-9 px-3 rounded-[10px] border-0 bg-[var(--surface-elevated)] text-[12px] text-[var(--text-primary)] flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-35 outline-none focus-visible:ring-2 focus-visible:ring-[var(--accent-primary)]";

/** Every tool of the menu in one list: its place, order, name, instruction and what is inside it. */
export const ToolsEditor: React.FC<{
  settings: AppSettings;
  update: (patch: Partial<AppSettings>) => void;
}> = ({ settings, update }) => {
  const ar = settings.uiLanguage === "ar";
  const tr = (arabic: string, english: string) => (ar ? arabic : english);
  const speak = tr("تحدّث", "Speak");
  const [open, setOpen] = useState("");
  /** The tool or choice whose name is being edited, and the drafts. */
  const [editing, setEditing] = useState("");
  const [name, setName] = useState("");
  const [text, setText] = useState("");
  const [askReset, setAskReset] = useState(false);

  const standard: Record<string, string> = {
    translate: tr("ترجمة", "Translate"),
    improve: tr("تحسين", "Improve"),
    understand: tr("شرح", "Understand"),
    reply: tr("رد", "Reply"),
    ask: tr("اسأل", "Ask"),
    lookup: tr("بحث", "Search"),
    edit: tr("تعديل", "Edit"),
    fullPanel: tr("القائمة الكاملة", "Full Panel"),
    fixGrammar: tr("تصحيح", "Fix"),
    rewrite: tr("صياغة", "Rewrite"),
    shorter: tr("أقصر", "Shorter"),
    expand: tr("أطول", "Longer"),
    toneChange: tr("النبرة", "Tone"),
    explain: tr("شرح", "Explain"),
    summarize: tr("تلخيص", "Summary"),
    bullets: tr("نقاط", "Bullets"),
    dictionary: tr("القاموس", "Dictionary"),
    wikipedia: tr("ويكيبيديا", "Wikipedia"),
    webSearch: "Google",
  };
  const title = (id: string) => titleOf(settings, id, standard[id] ?? id);
  const placeName = (place: Place) =>
    place === "menu" ? tr("القائمة", "Menu") : place === "more" ? tr("المزيد", "More") : tr("مخفية", "Hidden");
  const inMenu = toolsIn(settings, "menu").length;

  const startEdit = (id: string) => {
    const own = customPrompt(settings, id);
    setEditing(id);
    setName(own?.title ?? settings.customServiceTitles[keyOf(id)] ?? "");
    setText(own?.instruction ?? settings.customServicePrompts[keyOf(id)] ?? "");
  };
  const toggleOpen = (id: string) => {
    setEditing("");
    setAskReset(false);
    setName("");
    setText("");
    setOpen(open === id ? "" : id);
  };

  const fields = (id: string, onSave: () => void, saveLabel: string) => (
    <div className="px-4 pb-3 space-y-2">
      <MicField value={name} onChange={setName} hint={standard[id] ?? tr("اسم الأداة", "Tool name")} speakLabel={speak} />
      {(!standard[id] || hasInstruction(id)) && (
        <MicField
          value={text}
          onChange={setText}
          hint={standard[id] ? tr("تعليمات خاصة بك (اختياري)", "Your own instruction (optional)") : tr("ماذا تفعل بالنص؟", "What should it do with the text?")}
          speakLabel={speak}
          multiline
        />
      )}
      <button type="button" className={button} disabled={!standard[id] && !(name.trim() && text.trim())} onClick={onSave}>
        {saveLabel}
      </button>
    </div>
  );
  const editor = (id: string) =>
    fields(id, () => {
      update(editTool(settings, id, name, text));
      setEditing("");
    }, tr("حفظ", "Save"));

  const details = (id: string, first: boolean, last: boolean) => (
    <div className="pb-1">
      <Segmented options={PLACES} selected={placeOf(settings, id)} label={placeName} onPick={(place) => update(setPlace(settings, id, place))} />
      {inMenu >= MENU_LIMIT && placeOf(settings, id) !== "menu" && (
        <div className="px-4 pb-2 text-[11px] text-[var(--text-muted)]">{tr("القائمة ممتلئة. انقل أداة منها أولًا.", "The menu is full. Move a tool out of it first.")}</div>
      )}
      <div className="flex flex-wrap gap-2 px-4 pb-3">
        <button type="button" className={button} disabled={first} aria-label={tr("نقل لأعلى", "Move up")} onClick={() => update(moveTool(settings, id, -1))}>
          <ChevronUp size={15} />
        </button>
        <button type="button" className={button} disabled={last} aria-label={tr("نقل لأسفل", "Move down")} onClick={() => update(moveTool(settings, id, 1))}>
          <ChevronDown size={15} />
        </button>
        <button type="button" className={button} aria-expanded={editing === id} onClick={() => (editing === id ? setEditing("") : startEdit(id))}>
          <Pencil size={14} />
          {tr("تعديل", "Edit")}
        </button>
        {customPrompt(settings, id) && (
          <button
            type="button"
            className={button}
            style={{ color: "var(--status-danger)" }}
            onClick={() => {
              update(deleteTool(settings, id));
              toggleOpen("");
            }}
          >
            <Trash2 size={14} />
            {tr("حذف", "Delete")}
          </button>
        )}
      </div>
      {editing === id && editor(id)}
      {choicesOf(id).map((choice) => (
        <div key={choice} className="ps-3.5">
          <div className="flex items-center">
            <button
              type="button"
              className={`${button} ms-2`}
              aria-label={`${tr("تعديل", "Edit")}: ${title(choice)}`}
              aria-expanded={editing === choice}
              onClick={() => (editing === choice ? setEditing("") : startEdit(choice))}
            >
              <Pencil size={13} />
            </button>
            <div className="flex-1 min-w-0">
              <Toggle title={title(choice)} checked={!isOff(settings, choice)} onChange={(on) => update(setChoice(settings, id, choice, on))} />
            </div>
          </div>
          {editing === choice && editor(choice)}
        </div>
      ))}
    </div>
  );

  const row = (id: string, label: string, body: () => React.ReactNode) => (
    <div key={id}>
      <button
        type="button"
        aria-expanded={open === id}
        onClick={() => toggleOpen(id)}
        className="w-full min-h-[52px] flex items-center gap-2.5 px-4 py-2 text-start border-0 bg-transparent text-[var(--text-primary)] cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[var(--accent-primary)]"
      >
        <span className="flex-1 truncate text-[14px]">{label}</span>
        <ChevronDown size={16} className={`shrink-0 text-[var(--text-muted)] ${open === id ? "rotate-180" : ""}`} />
      </button>
      {open === id && body()}
    </div>
  );

  const captions: Record<Place, string> = {
    menu: tr(`في القائمة (${inMenu} من ${MENU_LIMIT})`, `In the menu (${inMenu} of ${MENU_LIMIT})`),
    more: tr("تحت «المزيد»", "Under More"),
    hidden: tr("مخفية", "Hidden"),
  };

  return (
    <>
      {PLACES.map((place) => {
        const tools = toolsIn(settings, place);
        return tools.length > 0 && (
          <Group key={place} caption={captions[place]}>
            {tools.map((id, i) => row(id, title(id), () => details(id, i === 0, i === tools.length - 1)))}
          </Group>
        );
      })}
      <Group>
        {row("+", tr("أداة جديدة", "New tool"), () =>
          fields("+", () => {
            update({ customPrompts: [...settings.customPrompts, { id: crypto.randomUUID(), title: name.trim(), instruction: text.trim() }] });
            toggleOpen("");
          }, tr("إضافة", "Add"))
        )}
        <button
          type="button"
          className="w-full min-h-[52px] px-4 py-2 text-start text-[14px] border-0 bg-transparent cursor-pointer outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[var(--accent-primary)]"
          style={{ color: askReset ? "var(--status-danger)" : "var(--text-primary)" }}
          onClick={() => {
            if (askReset) update(resetTools(settings));
            setAskReset(!askReset);
          }}
        >
          {askReset
            ? tr("اضغط مرة أخرى للتأكيد. أدواتك الخاصة لن تُحذف.", "Press again to confirm. Your own tools stay.")
            : tr("إرجاع الأدوات إلى الوضع الأصلي", "Reset tools to the original")}
        </button>
      </Group>
    </>
  );
};
