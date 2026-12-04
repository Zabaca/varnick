// Varnick kit v1, charts: drawn in SVG with their numbers as props. No chart library.
// Drawn at the container's real pixel width (ResizeObserver) so the 11.5px text stays 11.5px on a phone.
import React, { useEffect, useRef, useState } from "react";

const SERIES = ["var(--s1)", "var(--s2)", "var(--s3)", "var(--s4)", "var(--s5)"];
export const seriesColor = (i) => SERIES[i % SERIES.length];

function useWidth(initial = 560) {
  const ref = useRef(null);
  const [w, setW] = useState(initial);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const set = () => setW(Math.max(200, Math.floor(el.getBoundingClientRect().width)));
    set();
    const ro = new ResizeObserver(set);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  return [ref, w];
}

// A round upper bound and four gridlines for a max value.
function niceScale(max) {
  if (max <= 0) return { top: 4, ticks: [0, 1, 2, 3, 4] };
  const raw = max / 4;
  const mag = 10 ** Math.floor(Math.log10(raw));
  const step = [1, 2, 2.5, 5, 10].map((m) => m * mag).find((s) => s >= raw);
  return { top: step * 4, ticks: [0, 1, 2, 3, 4].map((i) => i * step) };
}

const fmt = (n) => n.toLocaleString("en-US");

function XLabels({ labels, xs, band, y, rotate }) {
  return labels.map((l, i) => (
    <text key={i} className="k-axis" x={xs[i]} y={y} textAnchor={rotate ? "end" : "middle"} transform={rotate ? `rotate(-35 ${xs[i]} ${y})` : undefined}>{l}</text>
  ));
}

export function Legend({ keys }) {
  return <div className="k-legend">{keys.map((k, i) => <span key={k.name}><i style={{ background: k.color ?? seriesColor(i) }} />{k.name}</span>)}</div>;
}

/* BarChart: data [{label, value}], one series, values written on the bars */
export function BarChart({ data, height = 220, color = seriesColor(0), title }) {
  const [ref, w] = useWidth();
  const ml = 36, mr = 6, mt = 20;
  const band = (w - ml - mr) / Math.max(1, data.length);
  const rotate = band < 46;
  const mb = rotate ? 46 : 26;
  const h = height, ph = h - mt - mb;
  const { top, ticks } = niceScale(Math.max(0, ...data.map((d) => d.value)));
  const y = (v) => mt + ph - (v / top) * ph;
  const bw = Math.min(band * 0.62, 44);
  const xs = data.map((_, i) => ml + band * i + band / 2);
  return (
    <div className="k-chart" ref={ref}>
      <svg width={w} height={h} role="img" aria-label={title ?? "Bar chart"}>
        {ticks.map((t) => (
          <g key={t}>
            <line className="k-gridline" x1={ml} x2={w - mr} y1={y(t)} y2={y(t)} />
            <text className="k-axis" x={ml - 6} y={y(t) + 4} textAnchor="end">{fmt(t)}</text>
          </g>
        ))}
        {data.map((d, i) => (
          <g key={i}>
            <rect x={xs[i] - bw / 2} y={y(d.value)} width={bw} height={Math.max(0, mt + ph - y(d.value))} rx="3" fill={color}><title>{`${d.label}: ${fmt(d.value)}`}</title></rect>
            <text className="k-value" x={xs[i]} y={y(d.value) - 5} textAnchor="middle">{fmt(d.value)}</text>
          </g>
        ))}
        <XLabels labels={data.map((d) => d.label)} xs={xs} band={band} y={h - mb + 16} rotate={rotate} />
      </svg>
    </div>
  );
}

/* LineChart: labels [..], series [{name, values}] drawn as lines over a faint area, last value written */
export function LineChart({ labels, series, height = 220, title }) {
  const [ref, w] = useWidth();
  const ml = 40, mr = 38, mt = 14;
  const step = (w - ml - mr) / Math.max(1, labels.length - 1);
  const rotate = step < 46;
  const mb = rotate ? 46 : 26;
  const h = height, ph = h - mt - mb;
  const { top, ticks } = niceScale(Math.max(0, ...series.flatMap((s) => s.values)));
  const y = (v) => mt + ph - (v / top) * ph;
  const xs = labels.map((_, i) => ml + step * i);
  return (
    <div className="k-chart" ref={ref}>
      <svg width={w} height={h} role="img" aria-label={title ?? "Line chart"}>
        {ticks.map((t) => (
          <g key={t}>
            <line className="k-gridline" x1={ml} x2={w - mr} y1={y(t)} y2={y(t)} />
            <text className="k-axis" x={ml - 6} y={y(t) + 4} textAnchor="end">{fmt(t)}</text>
          </g>
        ))}
        {series.map((s, si) => {
          const c = s.color ?? seriesColor(si);
          const pts = s.values.map((v, i) => `${xs[i]},${y(v)}`);
          return (
            <g key={s.name}>
              <path d={`M${xs[0]},${y(0)} L${pts.join(" L")} L${xs.at(-1)},${y(0)} Z`} fill={c} opacity=".12" />
              <path d={`M${pts.join(" L")}`} fill="none" stroke={c} strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />
              {s.values.map((v, i) => <circle key={i} cx={xs[i]} cy={y(v)} r="3" fill="var(--panel)" stroke={c} strokeWidth="2"><title>{`${labels[i]}: ${fmt(v)}`}</title></circle>)}
              <text className="k-value" x={xs.at(-1) + 7} y={y(s.values.at(-1)) + 4}>{fmt(s.values.at(-1))}</text>
            </g>
          );
        })}
        <XLabels labels={labels} xs={xs} y={h - mb + 16} rotate={rotate} />
      </svg>
    </div>
  );
}

/* Sparkline: values [..], a line and a dot at the end */
export function Sparkline({ values, width = 96, height = 28, color = seriesColor(0), label = "Trend" }) {
  const max = Math.max(...values), min = Math.min(...values);
  const span = max - min || 1;
  const x = (i) => 3 + (i * (width - 6)) / Math.max(1, values.length - 1);
  const y = (v) => height - 4 - ((v - min) / span) * (height - 8);
  return (
    <svg width={width} height={height} role="img" aria-label={label} style={{ display: "block" }}>
      <path d={`M${values.map((v, i) => `${x(i)},${y(v)}`).join(" L")}`} fill="none" stroke={color} strokeWidth="1.75" strokeLinejoin="round" strokeLinecap="round" />
      <circle cx={x(values.length - 1)} cy={y(values.at(-1))} r="2.6" fill={color} />
    </svg>
  );
}

/* Meter: a ring with the value in it */
export function Meter({ value, max = 100, label, unit = "%", size = 128, color = seriesColor(0) }) {
  const r = (size - 16) / 2, c = 2 * Math.PI * r, f = Math.max(0, Math.min(1, value / max));
  return (
    <svg width={size} height={size} role="meter" aria-valuenow={value} aria-valuemin={0} aria-valuemax={max} aria-label={label} style={{ display: "block" }}>
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--fill)" strokeWidth="10" />
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeWidth="10" strokeLinecap="round" strokeDasharray={`${c * f} ${c}`} transform={`rotate(-90 ${size / 2} ${size / 2})`} />
      <text className="k-meter-value" x="50%" y={size / 2 + 2} textAnchor="middle">{Math.round(value)}{unit}</text>
      <text className="k-meter-label" x="50%" y={size / 2 + 20} textAnchor="middle">{label}</text>
    </svg>
  );
}

/* StackedBar: rows [{label, parts:[n..]}], keys [{name}]; a bar per row, its total at the end */
export function StackedBar({ rows, keys, rowHeight = 22, gap = 10, title }) {
  const [ref, w] = useWidth();
  const labelW = Math.min(96, Math.max(58, w * 0.2)), totalW = 40;
  const plot = w - labelW - totalW - 6;
  const max = Math.max(1, ...rows.map((r) => r.parts.reduce((a, b) => a + b, 0)));
  const h = rows.length * (rowHeight + gap);
  return (
    <div className="k-chart" ref={ref}>
      <svg width={w} height={h} role="img" aria-label={title ?? "Stacked bar chart"}>
        {rows.map((r, ri) => {
          let x = labelW;
          const yy = ri * (rowHeight + gap);
          const total = r.parts.reduce((a, b) => a + b, 0);
          return (
            <g key={r.label}>
              <text className="k-axis" x={labelW - 8} y={yy + rowHeight / 2 + 4} textAnchor="end">{r.label}</text>
              {r.parts.map((p, pi) => {
                if (!p) return null;
                const bw = (p / max) * plot;
                const el = <rect key={pi} x={x} y={yy} width={Math.max(1, bw - 1)} height={rowHeight} rx="2" fill={keys[pi].color ?? seriesColor(pi)}><title>{`${r.label}, ${keys[pi].name}: ${fmt(p)}`}</title></rect>;
                x += bw;
                return el;
              })}
              <text className="k-value" x={x + 6} y={yy + rowHeight / 2 + 4}>{fmt(total)}</text>
            </g>
          );
        })}
      </svg>
      <Legend keys={keys} />
    </div>
  );
}
