# Troubleshooting Guide

**简体中文** | [English](TROUBLESHOOTING.en.md)

Organized as "symptom → cause → fix". Commands assume Windows PowerShell.

---

## Windows only reports 16GB RAM

**Symptom**: 2×16GB is physically installed, but `TotalVisibleMemorySize` from `Get-CimInstance Win32_OperatingSystem` is only ~16GB, `FreePhysicalMemory` is low, and the 33.6 GiB Qwen4 weights keep hitting the disk.

**Cause**: Radeon 880M shared memory / variable graphics memory (VGM) is held by a model running on the iGPU, or BIOS reserved half via UMA. Check GPU dedicated/shared usage with:

```powershell
Get-CimInstance Win32_ComputerSystem | Select-Object TotalPhysicalMemory
Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory
Get-Counter '\GPU Adapter Memory(*)\Dedicated Usage','\GPU Adapter Memory(*)\Shared Usage' |
  Select-Object -ExpandProperty CounterSamples |
  Where-Object { $_.CookedValue -gt 0 } |
  Select-Object Path, @{n='GB';e={[math]::Round($_.CookedValue/1GB,2)}}
```

**Fix**: Stop the model on the iGPU / unload iGPU inference jobs, or lower "variable graphics memory" in BIOS/AMD software (e.g. 512MB–2GB), and wait until `TotalVisibleMemorySize` returns to ~31–32GB before starting Qwen4. **Pure CPU inference does not need a large iGPU reservation.**

---

## Speed is only 5–10 tok/s

**Cause**: The weights do not fit in RAM and are being read from the pagefile, or another process is holding a large amount of memory.

```powershell
Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name, Id, @{n='GB';e={[math]::Round($_.WorkingSet64/1GB,2)}}
Get-CimInstance Win32_OperatingSystem | Select-Object FreePhysicalMemory, TotalVisibleMemorySize
```

**Checklist**:

- Unload models in the Ollama tray (a resident Ollama llama-server often holds ~9GB).
- Close WSL / Docker / large browser tabs.
- Confirm only one Qwen4 `llama-server` instance is running.
- With less than 4GB free RAM, 64K context is hard to sustain; temporarily lower `-c` to 32768 or use `--cache-type-v q4_0` to save more memory.

---

## `failed to find free space in the KV cache`

**Cause**: With llama.cpp's default multiple slots (`n_slots > 1`), requests share the 65536 KV pool; two long prompts whose combined length exceeds the limit fail.

**Fix**: Keep `-np 1` in the launch flags (single slot, requests queue); do not increase slots for concurrency.

---

## Vulkan / iGPU memory error on load (Ollama route)

```text
failed to allocate Vulkan0 buffer of size 902802368
```

**Cause**: Ollama tries to place the vision projector on Radeon 880M by default, but the 880M UMA pool is too small.

**Fix**: Set `num_gpu 0` on the Ollama side to force CPU; or use the CPU-only llama.cpp build as this repository does.

```text
ollama pull returns HTTP 412 → upgrade Ollama first: winget upgrade --id Ollama.Ollama
```

---

## Port binding failure

```text
couldn't bind HTTP server socket
```

Windows dynamic excluded port ranges may hold the port (`netstat` shows nothing, but bind fails). Check:

```powershell
netsh int ipv4 show excludedportrange protocol=tcp
```

Pick a port outside excluded ranges (default here is 9081; the script accepts `-Port`).

---

## Slow first round, faster second round

**Cause**: The first round reads cold pages and builds the MTP draft context; only after the page cache is warm does round 2 approach steady state.

**Fix**: The script already sends a 96-token warmup after `/health` is ready. When benchmarking, discard at least the first 1–2 rounds and report the mean of rounds 3–5.

---

## MTP is slower / output quality looks off

**Diagnose**: Check draft acceptance statistics in the logs:

- `timings.draft_n_accepted / timings.draft_n` in the end-to-end JSON;
- or `draft acceptance` in the llama-server log.

**Fix**:

- Acceptance below ~50%: remove `--spec-type draft-mtp` and compare;
- Less than 4GB memory headroom: MTP's extra context worsens paging; free memory first;
- Still not right: lower `--spec-draft-n-max` from 2 to 1, or go back to no MTP (bare ~16.2 tok/s).

---

## Thinking block too long / never stops

This repository keeps only `--reasoning-format deepseek`. **Do not stack** `--reasoning-budget`, `--no-reasoning-preserve`, and a client-side thinking toggle — using all together can produce very long output that never stops. Pass `"enable_thinking": false` on the request side to disable thinking.

---

## Dynamic timestamp causes a full re-prefill every time

llama.cpp's prompt cache is a strict prefix match. If the system prompt starts with `Current time: 2026-12-27 16:40:00`, every request has a different timestamp and the whole system prompt is recomputed.

**Fix**: Keep the system prompt fixed; or normalize timestamps/UUIDs only for `role=system` before forwarding.

---

## Pagefile and disk

- 33.6 GiB model > 32GB physical RAM, so a pagefile is required as a backstop; put it on the NVMe SSD, system-managed or fixed 16GB.
- Confirm at least 20–30GB free SSD space before running, to avoid stutter while the pagefile grows.
- Do not put the model file on an HDD or network drive; mmap reads will severely slow prefill.

---

## Verify version

```powershell
.\llama-server.exe --version
.\llama-bench.exe --version
```

Version tested in this repository: `llama.cpp b13728` (`version: 1.2.0-dev (build 13728, commit 3aac6b710)`). Older builds may lack the `qwen4` architecture or MTP path; do not mix these flags with them.