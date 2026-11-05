.PHONY: all pdf typst clean
all: pdf
pdf:
	@if command -v latexmk >/dev/null 2>&1; then \
		latexmk -xelatex -interaction=nonstopmode -halt-on-error main.tex; \
	elif command -v tectonic >/dev/null 2>&1; then \
		tectonic --keep-logs main.tex; \
	else \
		echo "Install XeLaTeX + latexmk or Tectonic; or upload the LaTeX sources to Overleaf (XeLaTeX)." >&2; exit 1; \
	fi
typst:
	typst compile report.typ legacy-typst.pdf
clean:
	rm -f main.aux main.log main.out main.toc main.synctex.gz main.fdb_latexmk main.fls
