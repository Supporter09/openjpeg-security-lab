# Input corpus

Seed images are fetched from [openjpeg-data](https://github.com/uclouvain/openjpeg-data)
by `scripts/01_setup_and_fetch.sh`. Upstream assets retain their original terms.
Downloaded seeds and generated mutations, queues and decoder outputs are not
tracked here. `jp2.dict` contains the JPEG 2000 fuzzing dictionary.

Before running AFL++, select a small subset of JP2 seeds:

```sh
mkdir -p corpus/afl_seeds
cp corpus/seeds/file{3,4,8,9}.jp2 corpus/afl_seeds/
```

The baseline verification script generates the malformed sample under
`corpus/corrupted/`. Input hashes for the saved baseline are recorded in
`evidence/metrics/milestone1_summary.json`.
