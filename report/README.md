# SoftSec report — Tidal English progress profile

`main.tex` is the primary source. `tidal-report.sty` is a project-local adaptation of the
CoreKnowledgeWiki-linked Tidal Reports v0.1.1 package (29 October 2026). The font loader adds explicit font-file fallbacks
for Tectonic; fonts are bundled under `fonts/` with their license. Typography,
colors and geometry retain the original profile.
`tidal-code.sty` is a project-local extension v0.1.0; it does not change the
shared template repository or claim a new shared release.

Build with `make pdf` (XeLaTeX via latexmk preferred; Tectonic supported).
Overleaf: upload main.tex, both .sty files and fonts/, choose XeLaTeX.
The original Typst source is retained; `make typst` writes legacy-typst.pdf so
it cannot overwrite the LaTeX deliverable.

## Reusable code components

```latex
\begin{ReportCommand}{Reproduction command}
opj_decompress -i input.jp2 -o output.pgm
\end{ReportCommand}

\begin{ReportOutput}{Observed output}
[ERROR] Malformed JP2 file format
\end{ReportOutput}

\begin{ReportCode}[language=C,numbers=left]{Source excerpt}
int main(void) { return 0; }
\end{ReportCode}
```

These blocks use selectable monospace text, the Tidal palette, restrained
borders, wrapping and page breaks. Titles identify command/source/output
without relying on color. Shell escape and external syntax highlighters are
not required. Use literal text inside these verbatim environments; do not
escape underscores. Use `\ReportPath{path/to/file}` for long inline paths.

The editorial revision narrows claims to the saved evidence and records open
issues in EDITORIAL-REVIEW.md. Shared Tidal v0.1.1 adds descriptive links;
the Wiki authoring rules have been updated. The code component remains local.
