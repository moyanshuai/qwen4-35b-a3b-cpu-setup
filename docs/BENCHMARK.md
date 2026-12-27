# 实测数据与公开记录对照

**简体中文** | [English](BENCHMARK.en.md)

本页记录本仓库配置的完整测量结果、口径说明，以及公开可查的同类记录。除非特别注明，所有“本机”数据均来自同一台机器：

| 项目 | 值 |
|---|---|
| 机型 | 机械革命 15Pro（MECHREVO WUJIE Series） |
| CPU | AMD Ryzen AI 9 H365，10 核 20 线程，Zen 5，24 MB L3 |
| 核显 | Radeon 880M（未使用，纯 CPU） |
| 内存 | 2 × 16GB Micron CT16G56C46S5.M8D1，DDR5-5600 双通道，理论 89.6 GB/s |
| 系统 | Windows 11 x64 |
| 模型 | Qwen4-35B-A3B，Ollama `qwen4:35b-a3b-q4_K_M` blob，Q4_K_M，36,078,191,648 字节（33.60 GiB） |
| 引擎 | llama.cpp b13728（`1.2.0-dev`，commit `3aac6b710`）；对照旧版 b12977（`1.1.1-dev`，commit `1579b0254`） |
| 电源/负载 | AC 供电，高性能；测试期间无其它模型/服务运行，起始空闲内存约 20.5GB |

> 口径：**纯 CPU** = 使用 `llama-win-cpu-x64` 构建，`backend = CPU`，不传 `-ngl`，自动加载 `ggml-cpu-zen4.dll`。

---

## 1. 端到端 A/B：b13728 vs b12977（2026-12-27）

测试参数与 [`configs/start-qwen4-64k.ps1`](../configs/start-qwen4-64k.ps1) 相同：

```text
-t 10 -c 65536 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 -fa auto
--spec-type draft-mtp --spec-draft-n-max 2
--temp 0.7 --top-p 0.95 --min-p 0.05 --top-k 20 --reasoning-format deepseek
```

方法：5 轮 × 1250 token，同一道题、同 seed `20261210`，关闭思考；第 3–5 轮均值作为热态成绩。

| 轮次 | b12977 第 1 次 | b12977 第 2 次 | b13728 |
|---|---:|---:|---:|
| 热身 96 tok | 9.67 | 10.43 | 11.80 |
| 1 | 20.78 | 20.34 | 22.49 |
| 2 | 24.42 | 24.18 | 25.32 |
| 3 | 24.32 | 24.49 | 25.31 |
| 4 | 23.99 | 24.46 | 25.39 |
| 5 | 24.36 | 24.17 | 25.30 |
| **热态 3–5 轮均值** | **24.22** | **24.37** | **25.33** |
| 草稿接受 | 735/1026（71.6%） | 738/1020（72.4%） | **756/984（76.8%）** |

| 对比 | 变化 |
|---|---:|
| 热态 vs b12977 均值 24.30 | **+4.2%**（对第 1 次 +4.6%） |
| 第 1 轮 vs 20.34–20.78 | +8.2% – +10.6% |
| 每轮墙钟 | 51–52 s → 49.5 s |

原始输出：

- [`data/raw/e2e-b12977-run1.txt`](../data/raw/e2e-b12977-run1.txt)
- [`data/raw/e2e-b12977-run2.txt`](../data/raw/e2e-b12977-run2.txt)
- [`data/raw/e2e-b13728-run1.txt`](../data/raw/e2e-b13728-run1.txt)

---

## 2. 裸 llama-bench A/B（关 MTP，2026-12-27）

命令参数：`-fa on -ctk q8_0 -ctv q8_0 -t 10 -p 512 -n 32 -d 0,4096`，两次交替运行抵消温度/顺序。

| 测试项 | b12977 第 1 次 | b12977 第 2 次 | b12977 均值 | b13728 第 1 次 | b13728 第 2 次 | b13728 均值 | 均值变化 |
|---|---:|---:|---:|---:|---:|---:|---:|
| `pp512` | 83.67 | 85.15 | 84.41 | 81.71 | 86.98 | 84.35 | −0.1% |
| `tg32` | 16.74 | 17.21 | 16.98 | 15.42 | 16.99 | 16.21 | −4.5% |
| `pp512 @ d4096` | 75.20 | 74.05 | 74.63 | 73.32 | 71.06 | 72.19 | −3.3% |
| `tg32 @ d4096` | 16.28 | 16.07 | 16.18 | 16.40 | 15.65 | 16.03 | −0.9% |

> 裸 `llama-bench` 在两次运行间有 ±3%–6% 的噪声；结论是 **b13728 的裸解码基本持平，提速来自 MTP 路径**。`--moe-cache-fit` 在纯 CPU 下为 no-op，不参与比较。

---

## 3. 历史基线（2026-12-09，b12977）

以下为早期基线，用于解释参数为什么这样选；与 12-27 的绝对值不可直接对比。

### 3.1 线程扫描（tok/s，64K + q8_0 KV，16K 时代测试）

| 线程数 | t8 | t9 | t10 | t14 | t16 |
|---|---:|---:|---:|---:|---:|
| 速度 | 16.06 | 16.55 | 15.94–16.55 | 10.16 | 9.21 |

结论：`-t 10`（10 个物理核，不启用 SMT）。开满 20 线程反而约慢一半。

### 3.2 KV 量化与上下文长度（tok/s，未开 MTP）

| KV 类型 | 16K | 32K | 64K | 128K | 256K |
|---|---:|---:|---:|---:|---:|
| f16 | 14.4 | 11.1 | — | — | — |
| q8_0 | 15.5 | 15.8 | **16.2** | 15.1 | 14.0 |

结论：64K + q8_0 是拐点；128K/256K 开始因 KV 内存压力掉速。

### 3.3 MTP 草稿深度（b12977 早期，tok/s）

| 配置 | 速度 |
|---|---:|
| `--spec-draft-n-max 2` | 18.84 |
| `--spec-draft-n-max 3` | 16.91 |
| `--spec-draft-n-max 1` | 16.46 |
| 纯 ngram | 16.83 |

结论：深度 2 是这台 10 核 CPU 的甜点；更深会在低接受率场景反亏。

### 3.4 长文与预填充（b12977，64K + q8_0 KV）

| 场景 | 数值 |
|---|---:|
| 短答稳态 | 22–25 tok/s（当时未开 MTP） |
| 长文 15,790 token | 14.86 tok/s（全程平均，1275 行 / 42.5 KB） |
| 预填充 4,468 token | 86.1 tok/s（52.2 s） |
| 预填充 12,356 token | 75.7 tok/s（163.6 s） |
| 冷装载到健康 | 70–90 s |

---

## 4. 带宽账：为什么 25 tok/s 是合理的

- Qwen4-35B-A3B 是 MoE：35B 总参，约 3B 激活（llama-bench 报 56.38B 是含 20.5B n-gram 嵌入表的统计口径）。
- Q4_K_M 每 token 需要读取约 **1.8–2.1 GB** 权重（激活专家 + 输出头等）。
- 这台机器 DDR5-5600 双通道理论带宽 **89.6 GB/s**。
- 无 MTP 的裸解码 16.21 tok/s ≈ 有效带宽 30–34 GB/s，约为理论值的 34%–38%（CPU 上的 MoE gather、内核开销、内存控制器效率都会吃掉带宽）。
- 开 MTP depth 2 后，实测 25.33 tok/s，是裸解码的 **1.56 倍**；这与 76.8% 的草稿接受率吻合（平均每步多产出约 1.6 个 token，草稿头只占少量额外读取）。
- 按此反推，这台机器的纯 CPU 4-bit 上限约 **35–40 tok/s**；冲击 50 tok/s 需要更高带宽平台（LPDDR5X-9600 153.6 GB/s、LPDDR6 或 256-bit）。

---

## 5. 公开记录对照

> 下表为公开资料摘录，**非本仓库复现**；口径、量化、是否开 MTP 并不完全一致。

| 设备 / 平台 | 内存 | 配置与口径 | 速度 | 来源 |
|---|---|---|---:|---|
| **本机：机械革命 15Pro，Ryzen AI 9 H365** | 32GB DDR5-5600，89.6 GB/s | Q4_K_M，llama.cpp b13728，64K，MTP depth 2 | **25.33 tok/s**（裸 16.21） | 本仓库 |
| Dell XPS 16（DHH 记录） | 64GB LPDDR5X-9600，153.6 GB/s | 纯 CPU，Qwen4-35B，512K + vision | 38 tok/s（prefill 461 tok/s） | [X 转述](https://x.com/ivan_bezdomny/status/2129825194512359865)、[agihunt](https://agihunt.info/p/1a24f34a4e66224316d1d0472b3) · **二手信息，未披露量化/引擎/是否 MTP，未独立复现** |
| Ryzen 7 4800U 迷你主机 | 32GB | Qwen4-35B-A3B-abliterated CPU32GB GGUF，MIX-Q4_K，改版 ik_llama.cpp + MTP，48K | 30.50 tok/s @25W（28.70 @16W） | [DEV](https://dev.to/samupitto/running-a-35b-moe-on-a-laptop-cpu-no-gpu-qwen4-cpu32gb-gguf-4b4n) |
| 尔英 Core Ultra 9 285H MoDT | 48GB DDR5-6000（24GB×2） | IQ4 约 30GB，纯 CPU | 19.49 tok/s（开 MTP 约 24） | [erying.cc](https://erying.cc/sys-nd/128.html)、[Bilibili](https://www.bilibili.com/opus/1284135143533969415) |
| XMG EVO 14，Ryzen AI 9 HX 470 | 32GB DDR5 | Qwen4-35B，Ollama 100% CPU，65,536 上下文 | 10.10 tok/s @45/65W（8.03 @25W） | [cosci.de](https://cosci.de/en/computer-en/qwen4-ollama-benchmark-rtx-3090-rtx-5070-ti-ryzen-ai-9-hx-470/) |

> 若你也有“轻薄本 + 核显但纯 CPU”的 Qwen4-35B-A3B 记录，欢迎按 [`CONTRIBUTING.md`](../CONTRIBUTING.md) 提 PR 或 Issue。

---

## 6. 复现与数据说明

- 机器可读表：[`data/benchmarks.csv`](../data/benchmarks.csv)
- 端到端原始输出：[`data/raw/`](../data/raw/)
- `llama-bench` 原始输出（本次整理版）：[`data/raw/llama-bench-summary.txt`](../data/raw/llama-bench-summary.txt)
- 该结果受以下因素影响：BIOS/电源模式、环境温度、后台进程、Windows 页面缓存状态、SSD 剩余空间。复跑时请固定同一电源模式并预热两轮。
- `llama-server --version` 与 `llama-bench` 输出里的 build/commit 比 JSON 里的 `version` 字段更可靠，报告成绩时请附上。