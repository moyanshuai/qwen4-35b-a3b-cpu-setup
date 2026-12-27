# Qwen4-35B-A3B Pure-CPU Setup Guide for Thin-and-Light Laptops

[简体中文](README.md) | **English**

![Model](https://img.shields.io/badge/model-Qwen4--35B--A3B-2f6feb)
![Backend](https://img.shields.io/badge/backend-llama.cpp%20b13728-2ea043)
![Decode](https://img.shields.io/badge/decode-25.33%20tok%2Fs-f0883e)
![Context](https://img.shields.io/badge/context-64K%20%2B%20MTP%20depth%202-8957e5)
![Deploy](https://img.shields.io/badge/deploy-one--click%20Windows-2ea043)
![License](https://img.shields.io/badge/license-MIT-555)

A complete, reproducible setup for running **Qwen4-35B-A3B** (35B total parameters / ~3B active MoE) on a **thin-and-light laptop with no discrete GPU**, using **CPU only**: hardware baseline, model and engine versions, every launch flag, benchmark data, pitfalls, and rollback.

> **Test machine**: MECHREVO 15Pro (WUJIE Series) · AMD Ryzen AI 9 H365 (10 cores / 20 threads, Zen 5) · 32GB DDR5-5600 dual-channel (89.6 GB/s theoretical) · Radeon 880M iGPU not used · Windows 11 x64
>
> **Result**: **25.33 tok/s** hot decode (Q4_K_M, 64K context, q8_0 KV, MTP depth 2, `-t 10`) · `pp512 84.35 tok/s` · `tg32 16.21 tok/s` (bare, no MTP)
>
> Just want it running: see **One-click deploy** below. Want the numbers: see [Measured data](#measured-data) and [`docs/BENCHMARK.en.md`](docs/BENCHMARK.en.md).

---

## One-click deploy (Windows 10/11 x64)

**Requirements**: Windows 10/11 x64, 32GB RAM (dual-channel recommended), at least 45GB free SSD space, and network access to GitHub and the Ollama download source.

```powershell
git clone https://github.com/moyanshuai/qwen4-35b-a3b-cpu-setup.git
cd qwen4-35b-a3b-cpu-setup
.\deploy.bat
```

No Git? Click **Code → Download ZIP** on the repository page, extract it, and double-click `deploy.bat`.

`deploy.ps1` automates the whole path:

1. Checks physical RAM and free disk space (warns when insufficient);
2. Locates Ollama; if missing, attempts `winget install Ollama.Ollama`, then ensures the service is running;
3. Pulls `qwen4:35b-a3b-q4_K_M` (~36GB; skipped when already present);
4. Downloads CPU-only `llama.cpp b13728` and verifies its SHA256;
5. Calls `configs\start-qwen4-64k.ps1` to start port 9081, run a 96-token warmup, and print decode speed and draft acceptance rate.

The first download usually takes 30–60 minutes depending on bandwidth; subsequent starts take tens of seconds. Useful options:

```powershell
.\deploy.bat -Port 9081 -Threads 10 -Context 65536 -DraftMax 2
.\deploy.bat -LlamaDir "$HOME\llama.cpp"
.\deploy.bat -NoStart          # prepare model and engine only
.\deploy.bat -ForceLlama       # force re-download / re-extract llama.cpp
```

> One-click deploy targets Windows x64 only (it downloads the `win-cpu-x64` build and uses the Windows Ollama package). On Linux / macOS, follow the manual steps below with the appropriate llama.cpp build for your platform.

---

## Why this configuration

This machine has only 10 physical cores and 89.6 GB/s of dual-channel DDR5-5600 bandwidth, so the bottleneck is **memory bandwidth**, not compute. Qwen4-35B-A3B's 4-bit weights are about 33.6 GiB; each generated token reads roughly 1.8–2.1 GB of weights. The configuration therefore focuses on three things: **read fewer bytes, use less memory, and produce more tokens per forward pass**.

- **Q4_K_M**: the original Q4_K_M keeps MoE expert layers at Q4_K (4.5 bpw), reading 22% fewer bytes than the Q5_K experts in the UD dynamic quant. In the 2026-12-10 head-to-head test, original Q4_K_M reached 23.44 tok/s vs 19.95 tok/s for the UD-Q4_K_M uncensored variant (+17.5%); their perplexity difference is within noise.
- **llama.cpp b13728**: the CPU-only build automatically loads `ggml-cpu-zen4.dll` (Zen 5 AVX-512). Compared with b12977, the end-to-end MTP path is +4.2%–4.6% faster; bare `llama-bench` is flat.
- **64K + q8_0 KV + `-fa auto`**: at 64K, f16 KV pushes weights out of RAM; q8_0 KV makes 64K the sweet spot (KV uses about 5–6 GB).
- **`--spec-type draft-mtp --spec-draft-n-max 2`**: the MTP draft head is created directly from the main GGUF, with **no separate draft file**. Depth 2 is optimal; on b13728 the draft acceptance rate was 756/984 = 76.8%, lifting bare decode from 16.2 tok/s to 25.33 tok/s.
- **`-t 10` + `-np 1`**: 10 physical cores, SMT off; a single slot owns the whole 64K KV cache and avoids `failed to find free space in the KV cache` on long prompts.

## Hardware baseline

| Item | Measured value |
|---|---|
| Laptop | MECHREVO 15Pro (MECHREVO WUJIE Series) |
| CPU | AMD Ryzen AI 9 H365, 10 cores / 20 threads, 24 MB L3, Zen 5, AVX-512 |
| iGPU | Radeon 880M (**not used**; llama.cpp runs the CPU backend) |
| RAM | 2 × 16GB Micron CT16G56C46S5.M8D1, DDR5-5600, dual-channel 128-bit |
| Theoretical memory bandwidth | 5600 MT/s × 8 B × 2 = **89.6 GB/s** |
| Storage | NVMe SSD (model and pagefile both on SSD) |
| OS | Windows 11 x64, PowerShell 7 (scripts are compatible with PowerShell 5.1) |
| Power | Plugged in, high-performance mode; other large model services stopped during tests |

> **Note**: 32GB RAM is a hard requirement. The 33.60 GiB model is larger than the ~31.1 GB usable RAM, so it runs via mmap + pagefile; decode speed drops noticeably when free memory is below 4GB. If Windows only reports 16GB, check [Troubleshooting](docs/TROUBLESHOOTING.en.md#windows-only-reports-16gb-ram) first — the iGPU shared memory / VGM usually accounts for the other half.

## Quick start (manual steps)

### 1. Prepare the model (download via Ollama; llama.cpp reuses the blob directly)

```powershell
ollama pull qwen4:35b-a3b-q4_K_M
ollama show qwen4:35b-a3b-q4_K_M --modelfile
```

The `qwen4:35b-a3b-q4_K_M` blob is pinned to:

```text
sha256-daea797ee6a0390bb39e5326cc8655400d2adaff038a9ef663991723546af1f5
```

Size: 36,078,191,648 bytes (33.60 GiB). Ollama stores it under `%USERPROFILE%\.ollama\models\blobs\` by default, or under `<OLLAMA_MODELS>\blobs\` when `OLLAMA_MODELS` is set. The start script searches both locations automatically.

### 2. Prepare llama.cpp (CPU-only build)

```powershell
curl.exe -L -o llama-b13728.zip https://github.com/ggml-org/llama.cpp/releases/download/b13728/llama-b13728-bin-win-cpu-x64.zip
Expand-Archive .\llama-b13728.zip -DestinationPath $HOME\llama.cpp -Force
```

Tested version: `1.2.0-dev (build 13728, commit 3aac6b710)`, CPU backend `ggml-cpu-zen4.dll`. On other CPUs, llama.cpp automatically loads the matching `ggml-cpu-*.dll`. For these flags (especially MTP and 64K KV), use b13728 or newer.

### 3. Start

```powershell
pwsh -File configs\start-qwen4-64k.ps1 -LlamaDir $HOME\llama.cpp
```

You can also place the `llama.cpp` folder next to the repository directory, or set `QWEN4_LLAMA_DIR` and double-click `configs\start-qwen4-64k.bat`. The script finds the model, launches `llama-server.exe`, waits for `/health`, sends a 96-token warmup, and prints speed and draft acceptance rate. Default port: `9081`; model alias: `Qwen4-35B-A3B`.

OpenAI-compatible API:

```powershell
curl.exe http://127.0.0.1:9081/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d '{"model":"Qwen4-35B-A3B","messages":[{"role":"user","content":"Hello"}],"max_tokens":512,"temperature":0.7}'
```

## Launch flags explained

`configs/start-qwen4-64k.ps1` is equivalent to:

```text
llama-server.exe
  -m <qwen4-35b-a3b-q4_K_M.gguf>
  --alias Qwen4-35B-A3B
  -t 10
  -c 65536
  -np 1
  --cache-type-k q8_0
  --cache-type-v q8_0
  -fa auto
  --spec-type draft-mtp
  --spec-draft-n-max 2
  --temp 0.7 --top-p 0.95 --min-p 0.05 --top-k 20
  --reasoning-format deepseek
  --host 127.0.0.1 --port 9081
```

| Flag | Value | Rationale / notes |
|---|---|---|
| `-t` | 10 | 10 physical cores, SMT off. Historical sweep: t8 16.06 / t9 16.55 / **t10 15.94–16.55** / t14 10.16 / t16 9.21 (tok/s) |
| `-c` | 65536 | 64K context; enough for 3D / long-code tasks, KV uses about 5–6 GB |
| `--cache-type-k/v` | q8_0 | 8-bit KV cache; roughly halves memory at 64K vs f16 |
| `-fa` | auto | FlashAttention; required for long contexts |
| `-np` | 1 | Single slot owns the 64K KV cache; multiple slots split it and fail on long prompts |
| `--spec-type` | draft-mtp | Uses the MTP layers inside the main GGUF; no `-md` draft file needed |
| `--spec-draft-n-max` | 2 | Guess at most 2 tokens per step; depth 2 measured best on this machine |
| `--temp / --top-p / --min-p / --top-k` | 0.7 / 0.95 / 0.05 / 20 | Measured baseline; stable for code and Chinese tasks |
| `--reasoning-format` | deepseek | Used with client-side `enable_thinking: false` to suppress runaway thinking blocks |

**Disable thinking**: pass `"enable_thinking": false` in the request (or use a client that exposes the switch). Keep only `--reasoning-format deepseek`; do **not** stack `--reasoning-budget`, `--no-reasoning-preserve`, and a client thinking toggle on top — enabling all four can produce very long outputs that never stop.

## Measured data

### 2026-12-27: b13728 vs b12977 (same machine, same prompt, same seed)

**End-to-end**: 65K context / q8_0 KV / `-fa auto` / MTP depth 2 / `-t 10` / thinking off; 5 rounds × 1250 tokens, same prompt and seed `20261210`, mean of rounds 3–5.

| Engine | Round 1 | Round 2 | Round 3 | Round 4 | Round 5 | Hot mean | Draft acceptance |
|---|---:|---:|---:|---:|---:|---:|---:|
| b12977 (run 1) | 20.78 | 24.42 | 24.32 | 23.99 | 24.36 | **24.22** | 735/1026 |
| b12977 (run 2) | 20.34 | 24.18 | 24.49 | 24.46 | 24.17 | **24.37** | 738/1020 |
| **b13728** | 22.49 | 25.32 | 25.31 | 25.39 | 25.30 | **25.33** | **756/984 (76.8%)** |

End-to-end improvement: **+4.2%–4.6%** hot; **+8.2%–10.6%** on round 1.

**Bare `llama-bench` (MTP off)**: `-fa on -ctk q8_0 -ctv q8_0 -t 10 -p 512 -n 32 -d 0,4096`, two interleaved runs.

| Test | b12977 mean | b13728 mean | Change |
|---|---:|---:|---:|
| `pp512` | 84.41 | 84.35 | −0.1% |
| `tg32` | 16.98 | 16.21 | −4.5% |
| `pp512 @ d4096` | 74.63 | 72.19 | −3.3% |
| `tg32 @ d4096` | 16.18 | 16.03 | −0.9% |

> Conclusion: the speedup comes from the MTP speculative-decoding path; bare decode is flat (±3%–6% is run-to-run noise). `--moe-cache-fit` is a no-op on pure CPU (`m.devs.empty()` in the source), so there is no need to add it.

### 2026-12-09 baseline (b12977, historical)

| Scenario | Steady-state speed | Notes |
|---|---:|---|
| 64K + q8_0 KV short answer | 16.2 tok/s | Before enabling MTP |
| Long text, 15,790 tokens | 14.86 tok/s | Full-run average, 1275 lines / 42.5 KB |
| Prefill 4,468 tokens | 86.1 tok/s | 52.2 s |
| Prefill 12,356 tokens | 75.7 tok/s | 163.6 s |
| Model load time | 70–90 s | Depends on disk cache state |

Full tables and raw logs: [`docs/BENCHMARK.en.md`](docs/BENCHMARK.en.md), [`data/benchmarks.csv`](data/benchmarks.csv).

## Compared with the 38 tok/s Dell XPS 16

| Item | This H365 | Dell XPS 16 (DHH report) |
|---|---:|---:|
| Memory | DDR5-5600 dual-channel, 89.6 GB/s | LPDDR5X-9600 dual-channel, 153.6 GB/s |
| CPU | 10 cores / 20 threads | Core Ultra X9 388H, 16 cores (4P+8E+4LPE) |
| RAM | 32GB | 64GB |
| Measured | **25.33 tok/s** (MTP on) | **38 tok/s** (prefill 461 tok/s, 512K + vision) |

- Bandwidth ratio **58%**, speed ratio **67%** (25.33 / 38); scaled linearly by bandwidth, this H365 is actually quite efficient.
- DHH's 38 tok/s is a second-hand post by an X user ([original post](https://x.com/ivan_bezdomny/status/2129825194512359865), [agihunt entry](https://agihunt.info/p/1a24f34a4e66224316d1d0472b3)). **Quantization, engine, whether MTP was on, and context fill level were not disclosed**, and it was not reproduced by this repository. "512K + vision" describes capability, not a 38 tok/s run at 512K filled context.
- The practical ceiling for this DDR5-5600 dual-channel laptop (4-bit, MTP on) is roughly **35–40 tok/s**; going higher requires LPDDR5X-9600 / LPDDR6 / 256-bit platforms.

More public data points: [`docs/BENCHMARK.en.md`](docs/BENCHMARK.en.md).

## Common pitfalls

| Symptom | Cause | Fix |
|---|---|---|
| Windows only reports 16GB RAM | 880M iGPU shared memory / VGM holds the other half (e.g. another model is running on the iGPU) | Stop iGPU workloads / reset variable graphics memory; confirm ~31GB is visible |
| Only 5–10 tok/s | Not enough free RAM; model is thrashing the pagefile | Close Ollama, WSL, large browser tabs; confirm free memory ≥4GB |
| `failed to find free space in the KV cache` | Multiple slots split the 64K KV cache | Keep `-np 1` |
| Generation slows down over long outputs | KV reads grow with context | Normal; limit single-turn length, or lower `-c` to 32768 |
| MTP makes things slower | Low draft acceptance (<50%) or memory pressure | Compare without `--spec-type draft-mtp`, or lower `--spec-draft-n-max` to 1 |
| `couldn't bind HTTP server socket` | Port falls in a Windows excluded port range | Use another port; check with `netsh int ipv4 show excludedportrange protocol=tcp` |
| Round 1 is 8–12 tok/s, round 2 is faster | Round 1 reads cold pages and builds the draft context | The script runs a 96-token warmup; measure from round 2 onward |

Full troubleshooting: [`docs/TROUBLESHOOTING.en.md`](docs/TROUBLESHOOTING.en.md).

## Repository layout

```text
.
├── README.md                 # 简体中文
├── README.en.md              # English
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── deploy.ps1                # One-click deploy: Ollama + model + llama.cpp + start
├── deploy.bat                # Double-click wrapper
├── configs/
│   ├── start-qwen4-64k.ps1   # Parameterized launch + health check + warmup
│   └── start-qwen4-64k.bat   # Double-click wrapper
├── docs/
│   ├── BENCHMARK.md / BENCHMARK.en.md
│   └── TROUBLESHOOTING.md / TROUBLESHOOTING.en.md
└── data/
    ├── benchmarks.csv        # Machine-readable benchmark table
    └── raw/                  # Raw end-to-end logs
```

## Reproduction requirements and limits

1. **Pure-CPU definition**: CPU-only llama.cpp build, no `-ngl`, iGPU not used for compute.
2. **Memory**: 32GB dual-channel DDR5-5600 or faster recommended; a 16GB machine cannot hold the 33.6 GiB weights in RAM.
3. **One-click deploy supports Windows x64 only**; Linux/macOS should follow the manual steps with their platform's llama.cpp build.
4. **Single-machine data**: all numbers come from one H365 laptop; BIOS, power mode, background load, and ambient temperature can cause ±3%–6% variation.
5. **Model license**: Qwen4-35B-A3B weights follow their upstream model license (Apache 2.0); this repository contains only configuration and scripts, not weights.

## License

[MIT](LICENSE) © 2026 moyanshuai