import React from "react";
import { MORPH_EASE, MORPH_MS } from "../lib/motion";

interface Props {
  /** A new value turns the old content into the new one. */
  viewKey: string;
  reducedMotion: boolean;
  /** Also carries the height over, where nothing around it does. */
  resize?: boolean;
  style?: React.CSSProperties;
  contentRef?: React.Ref<HTMLDivElement>;
  children: React.ReactNode;
}

/** Melts one view into the next: a still copy of the old one dissolves while the new one forms in its place. */
export class Morph extends React.Component<Props> {
  private box = React.createRef<HTMLDivElement>();
  private ghost: HTMLElement | null = null;

  getSnapshotBeforeUpdate(before: Props): { ghost: HTMLElement; height: number } | null {
    const content = this.box.current?.firstElementChild as HTMLElement | null;
    if (before.viewKey === this.props.viewKey || this.props.reducedMotion || !content) return null;
    const ghost = content.cloneNode(true) as HTMLElement;
    // A copy does not bring along what was typed.
    const typed = content.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>("input, textarea");
    ghost.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>("input, textarea").forEach((el, i) => (el.value = typed[i].value));
    ghost.querySelectorAll("[id]").forEach((el) => el.removeAttribute("id"));
    ghost.classList.add("morph-ghost");
    ghost.setAttribute("aria-hidden", "true");
    ghost.inert = true;
    ghost.style.width = `${content.offsetWidth}px`;
    return { ghost, height: content.offsetHeight };
  }

  componentDidUpdate(_: Props, __: unknown, old: { ghost: HTMLElement; height: number } | null) {
    const box = this.box.current;
    const content = box?.firstElementChild as HTMLElement | null;
    if (!old || !box || !content) return;
    const timing = { duration: MORPH_MS, easing: MORPH_EASE };
    this.ghost?.remove();
    this.ghost = old.ghost;
    box.append(old.ghost);
    const leaving = old.ghost.animate(
      [{ opacity: 1, filter: "blur(0px)", transform: "scale(1)" }, { opacity: 0, filter: "blur(6px)", transform: "scale(1.03)" }],
      { ...timing, fill: "forwards" }
    );
    leaving.onfinish = () => old.ghost.remove();
    content.animate(
      [{ opacity: 0, filter: "blur(6px)", transform: "scale(0.97)" }, { opacity: 1, filter: "blur(0px)", transform: "scale(1)" }],
      timing
    );
    if (this.props.resize) {
      box.animate(
        [{ height: `${old.height}px`, overflow: "hidden" }, { height: `${content.offsetHeight}px`, overflow: "hidden" }],
        timing
      );
    }
  }

  componentWillUnmount() {
    this.ghost?.remove();
  }

  render() {
    return (
      <div ref={this.box} className="relative">
        <div ref={this.props.contentRef} style={this.props.style}>
          {this.props.children}
        </div>
      </div>
    );
  }
}
