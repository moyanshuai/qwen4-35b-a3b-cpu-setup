# 排障手册

**简体中文** | [English](TROUBLESHOOTING.en.md)

本页按“现象 → 原因 → 处理”组织，命令默认在 Windows PowerShell 中执行。

---

## Windows 只看到 16GB 内存

**现象**：物理上插了 2×16GB，但 `Get-CimInstance Win32_OperatingSystem` 的 `TotalVisibleMemorySize` 只有 16GB 左右，`FreePhysicalMemory` 很低，Qwen4 33.6 GiB 权重频繁读盘。

**原因**：Radeon 880M 的共享显存 / 可变显存（VGM）被核显上运行的模型占用，或 BIOS 里把 UMA 划走了一半。用下面的命令看 GPU 专用/共享占用：

```powershell
Get-CimInstance Win32_ComputerSystem | Select-Object TotalPhysicalMemory
Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory
Get-Counter '\GPU Adapter Memory(*)\Dedicated Usage','\GPU Adapter Memory(*)\Shared Usage' |
  Select-Object -ExpandProperty CounterSamples |
  Where-Object { $_.CookedValue -gt 0 } |
  Select-Object Path, @{n='GB';e={[math]::Round($_.CookedValue/1GB,2)}}
```

**处理**：停掉核显上的模型/卸载核显推理任务，或重置 BIOS/AMD 软件里的“可变显存”为较小值（例如 512MB–2GB），等 `TotalVisibleMemorySize` 回到约 31–32GB 再启动 Qwen4。**纯 CPU 推理时不需要给核显留大显存。**

---

## 速度只有 5–10 tok/s

**原因**：权重装不进内存，正在从页面文件读；或别的进程占走了大量内存。

```powershell
Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name, Id, @{n='GB';e={[math]::Round($_.WorkingSet64/1GB,2)}}
Get-CimInstance Win32_OperatingSystem | Select-Object FreePhysicalMemory, TotalVisibleMemorySize
```

**检查清单**：

- 关掉 Ollama 托盘里的已加载模型（Ollama 的 llama-server 常驻会占约 9GB）。
- 关掉 WSL / Docker / 大内存浏览器标签。
- 确认 Qwen4 的 `llama-server` 只有一个实例。
- 空闲内存低于 4GB 时，64K 上下文很难稳定；可临时把 `-c` 降到 32768，或 `--cache-type-v q4_0` 再省内存。

---

## `failed to find free space in the KV cache`

**原因**：llama.cpp 默认多槽（`n_slots > 1`）时，多个请求共享 65536 的 KV 池；两个长 prompt 相加超过上限就失败。

**处理**：启动参数固定 `-np 1`（单槽，请求排队），不要为了并发把槽位调大。

---

## 加载报 Vulkan / 核显显存错误（Ollama 路线）

```text
failed to allocate Vulkan0 buffer of size 902802368
```

**原因**：Ollama 默认试图把视觉 projector 放到 Radeon 880M，但 880M 的 UMA 显存池不够。

**处理**：Ollama 侧加 `num_gpu 0` 强制 CPU；或者像本仓库一样直接用 CPU-only 的 llama.cpp。

```text
ollama pull 报 HTTP 412 → 先升级 Ollama：winget upgrade --id Ollama.Ollama
```

---

## 端口绑定失败

```text
couldn't bind HTTP server socket
```

Windows 的动态保留端口段可能把端口占走（`netstat` 看不到，但 bind 失败）。检查：

```powershell
netsh int ipv4 show excludedportrange protocol=tcp
```

换一个不在保留段的端口（本机默认用 9081；脚本支持 `-Port` 覆盖）。

---

## 首轮很慢、第二轮变快

**原因**：第一轮在读冷页并建立 MTP 草稿上下文；页面缓存热起来后第 2 轮才接近稳态。

**处理**：脚本已在 `/health` 就绪后发 96 token 热身。测速时至少丢弃前 1–2 轮，报告第 3–5 轮均值。

---

## MTP 反而变慢 / 输出质量异常

**判断**：看日志里的草稿接受统计：

- 端到端 JSON 的 `timings.draft_n_accepted / timings.draft_n`；
- 或 llama-server 日志中的 `draft acceptance`。

**处理**：

- 接受率低于约 50%：去掉 `--spec-type draft-mtp` 对比；
- 内存余量不足 4GB：MTP 的额外上下文会加剧换页，先释放内存；
- 仍不合适：把 `--spec-draft-n-max` 从 2 降到 1，或改回无 MTP（裸测约 16.2 tok/s）。

---

## 思考段太长 / 不停止

本仓库只保留 `--reasoning-format deepseek`。**不要同时叠加** `--reasoning-budget`、`--no-reasoning-preserve` 和客户端的 thinking 开关——组合使用可能出现超长输出不停止。请求侧传 `"enable_thinking": false` 关闭思考。

---

## 动态时间戳导致每次都重新预填充

llama.cpp 的 prompt cache 是严格前缀匹配。system prompt 开头如果是 `当前时间：2026-12-27 16:40:00`，每次请求时间戳不同，整段 system 都要重算。

**处理**：固定 system prompt；或只对 `role=system` 的时间戳/UUID 做归一化再转发。

---

## 页面文件与磁盘

- 33.6 GiB 模型 > 32GB 物理内存，需要页面文件兜底；把页面文件放在 NVMe SSD 上，系统自动管理或固定 16GB。
- 运行前确认 SSD 至少有 20–30GB 可用空间，避免页面文件扩展时卡顿。
- 模型文件不要放在机械硬盘或网络盘上，mmap 读取会严重拖慢 prefill。

---

## 确认版本

```powershell
.\llama-server.exe --version
.\llama-bench.exe --version
```

本仓库实测版本：`llama.cpp b13728`（`version: 1.2.0-dev (build 13728, commit 3aac6b710)`）。更旧版本可能没有 `qwen4` 架构或 MTP 路径，不建议混用参数。