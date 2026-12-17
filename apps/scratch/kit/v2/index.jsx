// Varnick kit v2, the React side: `import { Card } from "varnick-kit/v2"` (Scratch's server resolves the name, kit.ts). Each component renders the same markup and class
// names a plain HTML page writes by hand; the behaving ones (CopyButton, Media, Checklist, ReplyForm, SecretField, the deck's keys) work from kit.js, and Tabs switch in React. Importing this file brings
// the stylesheet and the script, so a React page needs no link or script tag.
import React, { createContext, useContext, useEffect, useId, useRef, useState } from "react";
import "./kit.css";
import "./kit.js";

const cx = (...a) => a.filter(Boolean).join(" ");
const part = (Tag, base) => ({ className, ...p }) => <Tag className={cx(base, className)} {...p} />;

/* Icons: a small set drawn in the kit. */
const PATHS = {
  check: <path d="M3.5 8.5l3 3 6-7" />,
  x: <path d="M4 4l8 8M12 4l-8 8" />,
  arrow: <path d="M3 8h10M9 4l4 4-4 4" />,
  copy: <><rect x="5.5" y="5.5" width="8" height="8" rx="1.5" /><path d="M10.5 5.5v-2a1 1 0 00-1-1h-6a1 1 0 00-1 1v6a1 1 0 001 1h2" /></>,
  info: <><circle cx="8" cy="8" r="6" /><path d="M8 7.2v3.6M8 5.2v.1" /></>,
  alert: <><path d="M8 2.2l6 10.6H2z" /><path d="M8 6.5v3M8 11.3v.1" /></>,
  clock: <><circle cx="8" cy="8" r="6" /><path d="M8 4.8V8l2.2 1.4" /></>,
  download: <path d="M8 2.5v8M4.5 7.5L8 11l3.5-3.5M3 13.5h10" />,
};
export function Icon({ name, className, ...p }) {
  return <svg className={cx("k-icon", className)} viewBox="0 0 16 16" aria-hidden="true" {...p}>{PATHS[name]}</svg>;
}

/* Shells. Page: the pane's full width (`column` holds it to one reading column). Dashboard: a header and a grid, full width (`contained` stops it at 76rem). Deck: slides that snap, move with the arrow keys, reflow on a phone and print one per page. */
export const Page = ({ column, className, ...p }) => <main className={cx("k-page", column && "k-page-column", className)} {...p} />;
export const Dashboard = ({ contained, className, ...p }) => <main className={cx("k-dashboard", contained && "k-dashboard-contained", className)} {...p} />;
export function DashboardHeader({ title, description, children }) {
  return (
    <header className="k-dash-header">
      <div><h1>{title}</h1>{description ? <p>{description}</p> : null}</div>
      {children}
    </header>
  );
}
export function Deck({ title, children, className, ...p }) {
  return (
    <main className={cx("k-deck", className)} aria-label={title} {...p}>
      {children}
      <div className="k-deck-bar"><span>{title}</span><span data-kit-counter /></div>
    </main>
  );
}
export function Slide({ kicker, className, children, ...p }) {
  return (
    <section className={cx("k-slide", className)} {...p}>
      <div className="k-slide-inner">
        {kicker ? <div className="k-kicker">{kicker}</div> : null}
        {children}
      </div>
    </section>
  );
}

/* Layout: a column, a row and a grid of 2, 3 or 4 columns that falls to one on a phone. */
export const Stack = ({ gap, className, ...p }) => <div className={cx(gap === "lg" ? "k-stack-lg" : "k-stack", className)} {...p} />;
export const Row = part("div", "k-row");
export const Grid = ({ cols = 2, className, ...p }) => <div className={cx("k-grid", `k-cols-${cols}`, className)} {...p} />;

/* Card */
export const Card = part("div", "k-card");
export const CardHeader = part("div", "k-card-header");
export const CardTitle = part("h3", "k-card-title");
export const CardDescription = part("p", "k-card-description");
export const CardContent = part("div", "k-card-content");
export const CardFooter = part("div", "k-card-footer");

/* Badge: default, secondary, outline, success, warning, destructive */
export function Badge({ variant = "default", className, ...p }) {
  return <span className={cx("k-badge", `k-badge-${variant}`, className)} {...p} />;
}

/* Alert: default, success, warning, destructive */
const ALERT_ICON = { default: "info", success: "check", warning: "alert", destructive: "alert" };
export function Alert({ variant = "default", className, children, ...p }) {
  return (
    <div role="alert" className={cx("k-alert", variant !== "default" && `k-alert-${variant}`, className)} {...p}>
      <Icon name={ALERT_ICON[variant]} />
      <div>{children}</div>
    </div>
  );
}
export const AlertTitle = part("div", "k-alert-title");
export const AlertDescription = part("div", "k-alert-description");

/* Table */
export function Table({ className, caption, children, ...p }) {
  return (
    <div className="k-table-wrap" role="region" aria-label={caption ?? "Table"} tabIndex={0}>
      <table className={cx("k-table", className)} {...p}>{caption ? <caption>{caption}</caption> : null}{children}</table>
    </div>
  );
}
export const TableHeader = part("thead", "");
export const TableBody = part("tbody", "");
export const TableRow = part("tr", "");
export const TableHead = part("th", "");
export const TableCell = part("td", "");

/* Tabs: shadcn's composition. Uncontrolled with `defaultValue`, or controlled with `value` and `onValueChange`; extra props pass through. A plain page's tabs are kit.js's. */
const TabsCtx = createContext({ id: "", value: "", select: () => {} });
export function Tabs({ defaultValue, value, onValueChange, className, children, ...p }) {
  const id = useId();
  const [own, setOwn] = useState(defaultValue);
  const current = value !== undefined ? value : own;
  const select = (next) => {
    if (value === undefined) setOwn(next);
    if (next !== current) onValueChange?.(next);
  };
  return (
    <TabsCtx.Provider value={{ id, value: current, select }}>
      <div data-kit-tabs data-kit-managed className={className} {...p}>{children}</div>
    </TabsCtx.Provider>
  );
}
export const TabsList = ({ className, ...p }) => <div role="tablist" className={cx("k-tabs-list", className)} {...p} />;
export function TabsTrigger({ value, children, className, onClick, onKeyDown, ...p }) {
  const { id, value: current, select } = useContext(TabsCtx);
  const on = value === current;
  const keys = (e) => {
    onKeyDown?.(e);
    if (e.defaultPrevented || !["ArrowRight", "ArrowLeft", "Home", "End"].includes(e.key)) return;
    const all = [...e.currentTarget.closest('[role="tablist"]').querySelectorAll('[role="tab"]')];
    const at = all.indexOf(e.currentTarget);
    const next = e.key === "Home" ? all[0] : e.key === "End" ? all.at(-1) : all[(at + (e.key === "ArrowRight" ? 1 : -1) + all.length) % all.length];
    e.preventDefault();
    next.focus();
    select(next.dataset.value);
  };
  return (
    <button
      type="button" role="tab" id={`${id}-t-${value}`} aria-controls={`${id}-p-${value}`} aria-selected={on} tabIndex={on ? 0 : -1}
      data-value={value} {...p} className={cx("k-tabs-trigger", className)}
      onClick={(e) => { onClick?.(e); if (!e.defaultPrevented) select(value); }} onKeyDown={keys}
    >
      {children}
    </button>
  );
}
export function TabsContent({ value, children, className, ...p }) {
  const { id, value: current } = useContext(TabsCtx);
  return (
    <div role="tabpanel" id={`${id}-p-${value}`} aria-labelledby={`${id}-t-${value}`} hidden={value !== current} {...p} className={cx("k-tabs-content", className)}>
      {children}
    </div>
  );
}

/* Button: default, secondary, outline, ghost, destructive; sizes default, sm, lg, icon */
export function Button({ variant = "default", size = "default", className, type = "button", ...p }) {
  return <button type={type} className={cx("k-btn", variant !== "default" && `k-btn-${variant}`, size !== "default" && `k-btn-${size}`, className)} {...p} />;
}

export const Separator = ({ orientation = "horizontal", className, ...p }) => (
  <div role="separator" aria-orientation={orientation} className={cx("k-separator", orientation === "vertical" && "k-separator-vertical", className)} {...p} />
);

export function Progress({ value = 0, max = 100, label, className, ...p }) {
  return (
    <div role="progressbar" aria-valuenow={value} aria-valuemin={0} aria-valuemax={max} aria-label={label} className={cx("k-progress", className)} {...p}>
      <span style={{ "--value": `${Math.max(0, Math.min(100, (value / max) * 100))}%` }} />
    </div>
  );
}

/* Stat: a number tile with its label and change; `children` is a slot (a sparkline) */
export function Stat({ label, value, delta, tone, hint, children }) {
  return (
    <div className="k-stat">
      <div className="k-stat-label">{label}</div>
      <div className="k-stat-value">{value}</div>
      <div className="k-stat-foot">
        <span className={tone ? `k-delta-${tone}` : undefined}>{delta ?? hint}</span>
        {children}
      </div>
    </div>
  );
}

/* Steps: a numbered plan or timeline */
export const Steps = part("ol", "k-steps");
export function Step({ title, children }) {
  return (
    <li className="k-step">
      <div className="k-step-title">{title}</div>
      {children ? <div className="k-step-body">{children}</div> : null}
    </li>
  );
}

/* DeviceFrame: kind phone or desktop */
export function DeviceFrame({ kind = "phone", url = "scratch.local", children }) {
  if (kind === "desktop") {
    return (
      <div className="k-device k-device-desktop">
        <div className="k-device-bar"><i /><i /><i /><span>{url}</span></div>
        <div className="k-device-screen">{children}</div>
      </div>
    );
  }
  return <div className="k-device k-device-phone"><div className="k-device-screen">{children}</div></div>;
}

/* Media: an image or an SVG that opens large. */
export function Media({ caption, children }) {
  return (
    <figure className="k-media">
      <button type="button" className="k-media-frame" data-kit-media aria-label={`Open large${caption ? `: ${caption}` : ""}`}>{children}</button>
      {caption ? <figcaption>{caption}</figcaption> : null}
    </figure>
  );
}

/* CopyButton: a code line with a button that copies it */
export function CopyButton({ text, label = "Copy" }) {
  return (
    <div className="k-copy">
      <code>{text}</code>
      <button type="button" className="k-btn k-btn-outline k-btn-sm" data-kit-copy={text}><Icon name="copy" /><span data-kit-label>{label}</span></button>
    </div>
  );
}

/* Checklist: ticks the page remembers */
export function Checklist({ name, items }) {
  return (
    <ul className="k-checklist" data-kit-check={name}>
      {items.map((t, i) => <li key={i}><label><input type="checkbox" /><span>{t}</span></label></li>)}
    </ul>
  );
}

/* ReplyForm: the user's words to the session */
export function ReplyForm({ placeholder = "Reply to the session", button = "Send" }) {
  const id = useId();
  return (
    <form className="k-reply" data-kit-reply>
      <label className="k-sr" htmlFor={id}>Reply to the session</label>
      <textarea id={id} className="k-field" placeholder={placeholder} />
      <div className="k-row"><Button type="submit" size="sm">{button}</Button><span className="k-reply-status" role="status" /></div>
    </form>
  );
}

/* SecretField: a secret (a key, a token) for a destination, never for the session. The field is a frame Scratch's server draws with the destination's name as Varnick gives it;
   the page names the destination (`dest`) and hears only that one was stored (`onStored`). Nothing of the value or the label is the page's. */
export function SecretField({ dest, onStored, className }) {
  const frame = useRef(null);
  useEffect(() => {
    const node = frame.current;
    if (!node || !onStored) return undefined;
    const heard = (e) => { if (e.detail && e.detail.stored) onStored(e.detail); };
    node.addEventListener("varnick-secret", heard);
    return () => node.removeEventListener("varnick-secret", heard);
  }, [onStored]);
  // The address is Scratch's own route, by its path alone (kit.js writes the same for a plain page's frame); a pinned theme goes with it, since the frame can't read the page's.
  const theme = typeof document === "undefined" ? null : document.documentElement.getAttribute("data-theme");
  const src = "/__varnick/secret?dest=" + encodeURIComponent(dest ?? "") + (theme === "light" || theme === "dark" ? "&theme=" + theme : "");
  return <iframe ref={frame} className={cx("k-secret", className)} data-kit-secret={dest} src={src} title="Secret field" />;
}

export * from "./charts.jsx";
