# Manuscript: ASPA

> **Status**: Preprint -- not yet submitted to a journal. Target venues under consideration include TODAES, TCAD, and DAC/ICCAD.

## Document structure

| File | Content |
|---|---|
| `main.tex` | Main document (preamble, abstract, conclusions, bibliography) |
| `introduccion.tex` | Section 1: Introduction and related work |
| `metodologia.tex` | Section 2: Materials and Methods (algebraic modeling, column-wise verification, patch synthesis, GF extension) |
| `resultados.tex` | Section 3: Experimental Results (24 circuits, 5 categories, fault sensitivity) |
| `discusion.tex` | Section 4: Discussion (interpretation, literature context, threats to validity, future work) |
| `figuras.tex` | TikZ/PGFPlots figure definitions (architecture diagram, scalability plot) |

## Bibliography files

Multiple `.bib` files are maintained from different phases of the literature review:

| File | Scope |
|---|---|
| `AlgConreferencias.bib` | Consolidated references for the current manuscript |
| `1p1.bib` ... `1p4.bib` | Phase 1 literature review (algebraic verification, Grobner bases) |
| `2p1.bib` | Phase 2 literature review (rectification, patch synthesis) |
| `d1pp.bib` | Additional references (formal methods, SAT, industrial flows) |

`main.tex` references `referencias.bib`. Create a symlink before compiling:

```bash
ln -s AlgConreferencias.bib referencias.bib
```

## Compilation

### Requirements

- TeX distribution with `pdflatex` and `biber` (TeX Live 2023+ or MiKTeX)
- LaTeX packages: `tikz`, `pgfplots` (>= 1.18), `booktabs`, `biblatex` (IEEE style), `amsmath`, `hyperref`

### Build

```bash
latexmk -pdf main.tex
```

Or manually:

```bash
pdflatex main.tex
biber main
pdflatex main.tex
pdflatex main.tex
```

## Paper sections overview

### Section 1: Introduction (~1800 words)
- Motivation: arithmetic circuit verification gap between detection and correction
- Related work: AMulet2, RevSCA, Gupta et al., Aghapour Sabbagh, Sampathkumar et al.
- Five contributions enumerated

### Section 2: Materials and Methods (~2500 words)
- Framework architecture (three-phase pipeline)
- Algebraic circuit modeling over F_2
- Column-wise verification with sampling (O(n*m) complexity)
- Patch synthesis: care-set formulation, GF(2) Gaussian elimination, Mobius transform
- Theorem 2.1: uniqueness of minimum patch (with proof)
- Extension to Galois fields GF(2^k)

### Section 3: Experimental Results (~3000 words)
- 24 circuits, 5 categories, 30 runs each
- Table 1: consolidated results (time, CV, terms, memory for all circuits)
- Table 2: fault model sensitivity (5 types x 5 sizes = 750 runs)
- Table 3: comparison with state-of-the-art
- Scalability analysis with regression (R^2 = 0.997)
- c6288 characterization with variable sample sizes

### Section 4: Discussion (~2000 words)
- Interpretation of results
- Relationship to literature (AMulet2, Gupta, Aghapour Sabbagh, Sampathkumar, Riener, Cosler)
- Threats to validity (internal, external, fault model)
- Future work (hybrid verification, non-regular architectures, larger GF, directed sampling)

## Figures

Figures are defined in `figuras.tex` using TikZ and PGFPlots (no external image files):

- **Figure 1** (`\figArquitectura`): ASPA pipeline architecture diagram
- **Figure 2** (`fig:scalability`): Scalability regression -- data from `../implementacion/results_estadisticos/`

## Working notes (not part of the manuscript)

| File | Purpose |
|---|---|
| `observaciones.txt` | Internal review observations (round 1) |
| `observaciones2.txt` | Follow-up observations (round 2) |
| `observaciones3.txt` | Pending observations (round 3) |
| `checkpoint.md` | Progress tracking for manuscript revisions |
| `propuesta*.md` | Section-level writing proposals and drafts |
| `resumenConclusiones.txt` | Conclusions summary notes |
