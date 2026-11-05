# Editorial review — OpenJPEG initial evaluation

5 November 2026. Applied Research Paper Writing skill from
https://github.com/Master-cai/Research-Paper-Writing-Skills/tree/main/research-paper-writing

## Compact outline and paragraph roles

1. Abstract — scope, recorded results, and limits.
2. Target and threat model — target/version, attacker control, protected assets.
3. Evaluation setup — complementary tool roles and actual configurations.
4. Results — two baseline files, dynamic campaign metrics, static candidates.
5. Limitations and next steps — unmatched settings, validation work, no safety ranking.
6. Conclusion — observed outcomes and next experimental priority.

Reverse outline: every paragraph supports scope, setup, observations or limits.
Removed course-alignment section, lecture references, assignment context,
long project roadmap, commit hash and repeated introductory explanations.
Kept input hashes in the existing evidence manifest rather than printing them.

## Claim–evidence map

| Claim | Evidence | Status |
|---|---|---|
| Valid file: 300,208 bytes, exit 0, 272 ms | evidence/metrics/milestone1_summary.json; evidence/asan/milestone1_valid_asan.log | Supported for this run |
| Malformed file: 24 bytes, exit 1, no reported ASan error | same summary; evidence/asan/milestone1_corrupted_asan.log | Supported for this file |
| Second-box type rejection, not proof of length-path testing | raw malformed log; overwrite at offset 16 in scripts/03_verify_milestone1.sh | Supported observation; claim narrowed |
| Radamsa: 200 trials / 92 s, 184 rejects, 16 decodes, no reported violations | evidence/metrics/radamsa_metrics.json | Supported as recorded |
| AFL++: 10,353 executions / 369 s, 469 new queue items, 2,744 edges, no saved crashes/hangs | evidence/metrics/afl_metrics.json | Supported as recorded |
| Static artifact: 103 warning and 3 error entries | severity tags in evidence/static_analysis/cppcheck_report.xml | Supported as raw entries, not unique confirmed defects |
| One tool is superior; dictionary improves detection | unequal budgets/seeds; no dictionary ablation | Needs new experiment; removed |
| No vulnerabilities; zero defects; complete reproducibility | short campaigns and two baseline files cannot establish these claims | Unsupported; removed |

## Skeptical review in five dimensions

- Contribution — pass for a progress report; presents a baseline, no claimed novelty.
- Writing clarity — pass after revision: stable names, one main message per paragraph,
  direct opening sentences, key terms emphasized, linked resource names.
- Experimental strength — needs new experiment: short runs, no repetitions,
  unequal budgets and seeds. These limits are explicit in the report.
- Evaluation completeness — needs new experiment: matched comparisons, common
  coverage measurement, dictionary ablation and static candidate reproductions.
- Method soundness — needs verification: static reachability and sanitizer detection
  assumptions. No unverified candidate is called an exploitable vulnerability.

## Source issues retained for follow-up

The previous total of 528 diagnostics conflicts with 530 raw severity-tag entries
(376 style, 103 warning, 48 portability, 3 error). The full XML does not parse
cleanly; a separate core-only XML has 97 entries and is a different scope.
Do not merge these or treat them as unique verified defects. The revision omits
the disputed total and asks for reconciliation; raw evidence is unchanged.

The corrupted-file script describes a box-length change, but offset 16 changes
the second box's type for this file. The saved rejection explicitly concerns type.
The report now describes the actual overwrite without claiming a length-path test.
No new fuzzing/security experiments were run in this editing task.

## Checks

Actual LaTeX compiled using Tectonic/XeTeX: 3 pages. All rendered pages checked.
No overfull/underfull boxes, font substitutions or unresolved citations/references.
The log contains only the benign shellesc warning that shell escape is disabled.
The link specimen was built using the local font-loading adaptation and checked
visually; the PDF contains the expected OpenJPEG hyperlink target.

The original Tidal profile takes precedence over the new skill's generic booktabs
advice: full fine grid and pale header are intentionally retained.
