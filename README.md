# Math 234a final presentation

A 15–20 minute lecture that derives one result of Datta, Ghosh \& Kondev,
"How to assemble a scale-invariant gradient", *eLife* 11:e71365 (2022), step by step with the
methods of Math 234a: in a cylindrical cell the gradient length is λ = R/2.405, by the same
calculation as Poisson's equation in a strip from class. Plus one small extension (bulk decay).
Since 2026-12-02 the talk covers only the cylinder (the professor's advice at office hours: one
problem, in detail, with the methods from class).

> Analytical reproduction is the main content; simulations are used to reproduce the paper's
> figures and to check the analysis.

## Layout

|Path|What it is|
|-|-|
|`content/content.md`|Content draft (Chinese, with English slide text): structure, derivations, rigor notes, timing|
|`content/script.md`|Speaking script: English words to say on every slide, Chinese cues for the board and GIFs, per-slide times, checkpoints, prepared answers for questions|
|`slides/main.tex`|Beamer slides: 13 main frames + backups B1–B8. Slide 7 shows its formulas in three builds (two clicks); `\\cylbuildsfalse` in the preamble makes it one static page instead|
|`slides/handout.tex`|Handout version for the Moodle PDF: compiles `main.tex` with beamer's `handout` option, one page per frame|
|`slides/data/\*.csv`|Data behind every figure (already generated)|
|`slides/figs/\*.png`|Still frames of the two GIFs (backup B8; the static backups of the animations)|
|`scripts/make\_data.ps1`|Exact/series solutions: sphere (images), cylinder (Bessel series), accuracy table, λ(R)|
|`scripts/fd\_check.ps1`|Finite-volume check of the cylinder result (C# solver inside PowerShell)|
|`scripts/make\_gifs.ps1`|Draws the two GIF loops and their still frames (System.Drawing + a small GIF encoder)|
|`demo/sphere-collapse.gif`|Goes with backup B2 (not played: the talk covers only the cylinder), 4.9 s loop: R = 5, 10, 20 µm against z (three curves), then against z/R (one curve)|
|`demo/drum-mode.gif`|Played on slide 7, 4 s loop: the cross-section as a drum clamped at the rim, vibrating in its slowest mode J0(2.405 r/R)|
|`demo/gradient-demos.html`|Optional, for questions: Brownian particles in an absorbing cylinder (fitted λ vs R/2.405), and the exact cross-section converging to J0 with distance. Offline, Chrome/Edge|

Talk rhythm (board, GIFs, fallbacks): `content/content.md` section 8. What to say, slide by slide, with
times: `content/script.md`.

## Visual system (defined once, in the preamble of `slides/main.tex`)

* Editorial layout: flush-left serif headlines, each slide laid out for its own content. No cards,
rounded boxes, shadows, gradients or decorative icons; hierarchy comes from type size, white space,
alignment and thin rules.
* Colours: ink `#1C2127` (text), main `#23466E` (structure, data), accent `#C8462B` (one thing per slide:
the result to remember, or the absorbing wall c = 0), muted `#5F6873`, hair `#BFC6CE` (rules).
Ordered series use tints of main (45%, 72%, 100%) with solid, dashed and dotted lines. Key results
are coloured, not boxed (the board keeps its boxes).
* Type: Latin Modern Roman (headlines, small-caps labels) and Latin Modern Sans (text and math).
The GIFs use the same colours but Segoe UI, because System.Drawing cannot draw Latin Modern.
* Plots: open axes (left and bottom), ticks outside, no grid, borderless legends.
* Running foot: section name on the left (Cylinder I/II/III, Backup B1–B8, ...), page number on the
right; backups are not numbered.

## Build the slides

No local LaTeX is needed. On Overleaf: upload the `slides/` folder (keep `data/` and `figs/` next to
`main.tex`), set the main document to `main.tex`, compiler pdfLaTeX. Packages used: beamer,
appendixnumberbeamer, tikz, pgfplots, amsmath, booktabs, lmodern (all standard on Overleaf). Without
`figs/`, backup B8 shows a one-line grey note instead of failing.

For the Moodle PDF, set the main document to `handout.tex` and recompile: the three builds of slide 7
become one complete page. Set it back to `main.tex` for the talk version.

## Regenerate the data and the GIFs (Windows PowerShell 5.1+, no Python)

```
powershell -ExecutionPolicy Bypass -File scripts\\make\_data.ps1
powershell -ExecutionPolicy Bypass -File scripts\\fd\_check.ps1
powershell -ExecutionPolicy Bypass -File scripts\\make\_gifs.ps1
```

Each finishes in a few seconds. They overwrite `slides/data/`, `demo/\*.gif` and `slides/figs/`.

## Verified numbers (from the scripts)

* Cylinder: fitted λ = 4.156, 4.158, 4.158 µm for total lengths 40, 60, 80 µm; R/2.405 = 4.158 µm (R = 10 µm).
* Single-mode accuracy: local λ / (R/2.405) = 1.155, 1.033, 1.0015, 1.0001 at 0.5R, R, 2R, 3R from the source.
* Finite volumes: error in λ = 0.40%, 0.10%, 0.024%, 0.005% for h = 1, 0.5, 0.25, 0.125 µm (second order);
outflow equals the source on every grid.
* Bulk decay: scaling exponent α = d ln λ / d ln R = 2.405²/(2.405² + Φ²); α = 0.900 at Φ = 0.8016, so α ≥ 0.9 iff R ≲ 0.8 √(Dτ).

