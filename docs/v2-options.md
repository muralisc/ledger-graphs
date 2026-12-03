# V2 options (exploration, not started)

Status: **idea only**, written 2026-12-03. Nothing here is implemented.

## Goal
V1 renders gnuplot PNGs and emails them, so graphs can be read offline. V2 should
keep that, and also offer rich graphs when online: hover for values, zoom, toggle
series. Ideally one solution covers both.

## Shape: three layers
1. **Data.** ledger to a TSV per report. Keep the V1 bash/ledger queries and
   their `tests/golden/*.tmp` files unchanged.
2. **Render.** One chart spec produces both an interactive HTML page and a
   static PNG/SVG.
3. **Delivery.** Email, a static dashboard on the NUC, or synced files.

Because each V1 script already writes a TSV, scripts can move to the new renderer
one at a time.

A self-contained HTML file (chart library inlined) works with no network, so
offline readers get interactivity too. The PNG stays as the quick-glance
fallback.

## Preferred: Vega-Lite
- Declarative JSON spec per chart (write it by hand or with Altair in Python).
- `vl-convert` renders PNG/SVG **without a headless browser**, which keeps cron simple.
- Interactive HTML via vega-embed, inlined (~1 MB) for offline use.
- Encoding colour, point shape and dash pattern to the same field is one line.
  Keep this, because the reader is colour-blind and colour alone doesn't work.
- The spec is plain JSON, so it can be golden-tested like the TSVs.

Pilot: script 6 (buckets). Compare it with the gnuplot output, then migrate the
rest.

Delivery to pair with it:
- **Email:** inline PNGs plus one self-contained `report.html` attachment. Test
  whether the Gmail mobile app runs JS in an HTML attachment; if not, the file
  has to be opened in a browser.
- **NUC dashboard:** cron writes a static `index.html`, served over Tailscale
  with a Homepage tile. No database, no app server.

## Alternatives considered
| Option | Why not preferred (for now) |
|---|---|
| Plotly + kaleido | Richest interactions, but kaleido bundles headless Chrome; ~3.5 MB HTML |
| ECharts (Node SSR) | Polished, but adds a Node toolchain |
| uPlot / Chart.js | Tiny, but PNG export needs Playwright |
| Quarto / Jupyter report | Good for a single monthly report document; heavier toolchain |
| Obsidian notes + charts plugin | Interactive and offline on the phone via LiveSync, but depends on plugins and adds churn to the vault history |
| Grafana / Streamlit / Dash | Need an always-on server (Grafana also needs a DB); email needs screenshots; overkill |
| Paisa (reads ledger-cli directly) | Worth an afternoon's trial for online exploration; unclear whether it handles automated `Buckets:*` postings and earmarks; no email |
| Fava (beancount) | Needs the journal converted; automated and virtual bucket postings don't map cleanly |

## Open questions
1. Where is the offline reading done? The Gmail app on a phone, or a laptop?
   This decides whether HTML attachments are enough.
2. Is Python (Altair / vl-convert) acceptable in the pipeline, or stay with bash
   plus a CLI?
3. Is drill-down from a chart to its transactions wanted? That would argue for
   Paisa or a live app over static HTML.
