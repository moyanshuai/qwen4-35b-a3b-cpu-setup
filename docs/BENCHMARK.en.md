# Benchmark Data and Public Reference Points

**简体中文** | [English](BENCHMARK.en.md)

This page documents the full measurements for this repository's configuration, the test methodology, and comparable public records. Unless noted otherwise, all "this machine" data comes from the same laptop:

| Item | Value |
|---|---|
| Laptop | MECHREVO 15Pro (MECHREVO WUJIE Series) |
| CPU | AMD Ryzen AI 9 H365, 10 cores / 20 threads, Zen 5, 24 MB L3 |
| iGPU | Radeon 880M (unused; CPU only) |
| RAM | 2 × 16GB Micron CT16G56C46S5.M8D1, DDR5-5600 dual-channel, 89.6 GB/s theoretical |
| OS | Windows 11 x64 |
| Model | Qwen4-35B-A3B, Ollama `qwen4:35b-a3b-q4_K_M` blob, Q4_K_M, 36,078,191,648 bytes (33.60 GiB) |
| Engine | llama.cpp b13728 (`1.2.0-dev`, commit `3aac6b710`); baseline b12977 (`1.1.1-dev`, commit `1579b0254`) |
| Power / load | AC power, high-performance mode; no other model/service running during tests, ~20.5GB free RAM at start |

> Definition: **CPU only** = `llama-win-cpu-x64` build, `backend = CPU`, no `-ngl`, automatically loads `ggml-cpu-zen4.dll`.

---

## 1. End-to-end A/B: b13728 vs b12977 (2026-12-27)

Parameters are identical to [`configs/start-qwen4-64k.ps1`](../configs/start-qwen4-64k.ps1):

```text
-t 10 -c 65536 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 -fa auto
--spec-type draft-mtp --spec-draft-n-max 2
--temp 0.7 --top-p 0.95 --min-p 0.05 --top-k 20 --reasoning-format deepseek
```

Method: 5 rounds × 1250 tokens, same prompt, same seed `20261210`, thinking disabled; mean of rounds 3–5 is the hot score.

| Round | b12977 run 1 | b12977 run 2 | b13728 |
|---|---:|---:|---:|
| Warmup 96 tok | 9.67 | 10.43 | 11.80 |
| 1 | 20.78 | 20.34 | 22.49 |
| 2 | 24.42 | 24.18 | 25.32 |
| 3 | 24.32 | 24.49 | 25.31 |
| 4 | 23.99 | 24.46 | 25.39 |
| 5 | 24.36 | 24.17 | 25.30 |
| **Hot mean (rounds 3–5)** | **24.22** | **24.37** | **25.33** |
| Draft acceptance | 735/1026 (71.6%) | 738/1020 (72.4%) | **756/984 (76.8%)** |

| Comparison | Change |
|---|---:|
| Hot vs b12977 mean 24.30 | **+4.2%** (+4.6% vs run 1) |
| Round 1 vs 20.34–20.78 | +8.2% – +10.6% |
| Wall time per round | 51–52 s → 49.5 s |

Raw output:

- [`data/raw/e2e-b12977-run1.txt`](../data/raw/e2e-b12977-run1.txt)
- [`data/raw/e2e-b12977-run2.txt`](../data/raw/e2e-b12977-run2.txt)
- [`data/raw/e2e-b13728-run1.txt`](../data/raw/e2e-b13728-run1.txt)

---

## 2. Bare llama-bench A/B (MTP off, 2026-12-27)

Command parameters: `-fa on -ctk q8_0 -ctv q8_0 -t 10 -p 512 -n 32 -d 0,4096`; two interleaved runs to cancel thermal/order effects.

| Test | b12977 run 1 | b12977 run 2 | b12977 mean | b13728 run 1 | b13728 run 2 | b13728 mean | Mean change |
|---|---:|---:|---:|---:|---:|---:|---:|
| `pp512` | 83.67 | 85.15 | 84.41 | 81.71 | 86.98 | 84.35 | −0.1% |
| `tg32` | 16.74 | 17.21 | 16.98 | 15.42 | 16.99 | 16.21 | −4.5% |
| `pp512 @ d4096` | 75.20 | 74.05 | 74.63 | 73.32 | 71.06 | 72.19 | −3.3% |
| `tg32 @ d4096` | 16.28 | 16.07 | 16.18 | 16.40 | 15.65 | 16.03 | −0.9% |

> Bare `llama-bench` has ±3%–6% run-to-run noise; the conclusion is that **bare decode on b13728 is flat, and the speedup comes from the MTP path**. `--moe-cache-fit` is a no-op on pure CPU and is excluded.

---

## 3. Historical baseline (2026-12-09, b12977)

These early baselines explain why the parameters were chosen; do not compare absolute values directly with the 12-27 results.

### 3.1 Thread sweep (tok/s, 64K + q8_0 KV, 16K-era test)

| Threads | t8 | t9 | t10 | t14 | t16 |
|---|---:|---:|---:|---:|---:|
| Speed | 16.06 | 16.55 | 15.94–16.55 | 10.16 | 9.21 |

Conclusion: `-t 10` (10 physical cores, SMT off). Using all 20 threads is about half as fast.

### 3.2 KV quantization and context length (tok/s, MTP off)

| KV type | 16K | 32K | 64K | 128K | 256K |
|---|---:|---:|---:|---:|---:|
| f16 | 14.4 | 11.1 | — | — | — |
| q8_0 | 15.5 | 15.8 | **16.2** | 15.1 | 14.0 |

Conclusion: 64K + q8_0 is the sweet spot; 128K/256K starts losing speed to KV memory pressure.

### 3.3 MTP draft depth (early b12977, tok/s)

| Config | Speed |
|---|---:|
| `--spec-draft-n-max 2` | 18.84 |
| `--spec-draft-n-max 3` | 16.91 |
| `--spec-draft-n-max 1` | 16.46 |
| Pure ngram | 16.83 |

Conclusion: depth 2 is the sweet spot for this 10-core CPU; deeper drafts lose when acceptance drops.

### 3.4 Long text and prefill (b12977, 64K + q8_0 KV)

| Scenario | Value |
|---|---:|
| Short-answer steady state | 22–25 tok/s (MTP off at the time) |
| Long text 15,790 tokens | 14.86 tok/s (full-run average, 1275 lines / 42.5 KB) |
| Prefill 4,468 tokens | 86.1 tok/s (52.2 s) |
| Prefill 12,356 tokens | 75.7 tok/s (163.6 s) |
| Cold load to healthy | 70–90 s |

---

## 4. Bandwidth budget: why 25 tok/s makes sense

- Qwen4-35B-A3B is an MoE model: 35B total, ~3B active (the 56.38B reported by llama-bench is the accounting including the 20.5B n-gram embedding table).
- Q4_K_M reads about **1.8–2.1 GB** of weights per token (activated experts + output head, etc.).
- This laptop's DDR5-5600 dual-channel theoretical bandwidth is **89.6 GB/s**.
- Bare decode without MTP at 16.21 tok/s ≈ 30–34 GB/s effective bandwidth, about 34%–38% of theoretical (MoE gather on CPU, kernel overhead, and memory-controller efficiency all consume bandwidth).
- With MTP depth 2, measured 25.33 tok/s is **1.56×** bare decode; this matches the 76.8% draft acceptance rate (about 1.6 tokens produced per step on average, with only a small extra read for the draft head).
- Working backward, the pure-CPU 4-bit ceiling of this laptop is about **35–40 tok/s**; reaching 50 tok/s requires a higher-bandwidth platform (LPDDR5X-9600 at 153.6 GB/s, LPDDR6, or 256-bit).

---

## 5. Public reference points

> The table below is excerpted from public sources and **not reproduced by this repository**; quantization, engine, and whether MTP was enabled are not directly comparable.

| Device / platform | RAM | Config / methodology | Speed | Source |
|---|---|---|---:|---|
| **This laptop: MECHREVO 15Pro, Ryzen AI 9 H365** | 32GB DDR5-5600, 89.6 GB/s | Q4_K_M, llama.cpp b13728, 64K, MTP depth 2 | **25.33 tok/s** (bare 16.21) | This repository |
| Dell XPS 16 (DHH report) | 64GB LPDDR5X-9600, 153.6 GB/s | CPU only, Qwen4-35B, 512K + vision | 38 tok/s (prefill 461 tok/s) | [X repost](https://x.com/ivan_bezdomny/status/2129825194512359865), [agihunt](https://agihunt.info/p/1a24f34a4e66224316d1d0472b3) · **second-hand; quantization/engine/MTP not disclosed; not independently reproduced** |
| Ryzen 7 4800U mini PC | 32GB | Qwen4-35B-A3B-abliterated CPU32GB GGUF, MIX-Q4_K, modified ik_llama.cpp + MTP, 48K | 30.50 tok/s @25W (28.70 @16W) | [DEV](https://dev.to/samupitto/running-a-35b-moe-on-a-laptop-cpu-no-gpu-qwen4-cpu32gb-gguf-4b4n) |
| Erying Core Ultra 9 285H MoDT | 48GB DDR5-6000 (24GB×2) | IQ4 ~30GB, CPU only | 19.49 tok/s (with MTP ~24) | [erying.cc](https://erying.cc/sys-nd/128.html), [Bilibili](https://www.bilibili.com/opus/1284135143533969415) |
| XMG EVO 14, Ryzen AI 9 HX 470 | 32GB DDR5 | Qwen4-35B, Ollama 100% CPU, 65,536 context | 10.10 tok/s @45/65W (8.03 @25W) | [cosci.de](https://cosci.de/en/computer-en/qwen4-ollama-benchmark-rtx-3090-rtx-5070-ti-ryzen-ai-9-hx-470/) |

> If you also have a "thin-and-light laptop with an iGPU but pure CPU" Qwen4-35B-A3B record, submit a PR or Issue following [`CONTRIBUTING.md`](../CONTRIBUTING.md).

---

## 6. Reproduction and data notes

- Machine-readable table: [`data/benchmarks.csv`](../data/benchmarks.csv)
- Raw end-to-end output: [`data/raw/`](../data/raw/)
- Raw `llama-bench` output (summary of this set): [`data/raw/llama-bench-summary.txt`](../data/raw/llama-bench-summary.txt)
- Results are affected by BIOS/power mode, ambient temperature, background processes, Windows page-cache state, and free SSD space. Pin the same power mode and warm up for two rounds when re-running.
- The build/commit in `llama-server --version` and `llama-bench` output is more reliable than the JSON `version` field; include it when reporting results.