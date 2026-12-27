# Qwen4-35B-A3B 纯 CPU 轻薄本配置指南

**简体中文** | [English](README.en.md)

![Model](https://img.shields.io/badge/model-Qwen4--35B--A3B-2f6feb)
![Backend](https://img.shields.io/badge/backend-llama.cpp%20b13728-2ea043)
![Decode](https://img.shields.io/badge/decode-25.33%20tok%2Fs-f0883e)
![Context](https://img.shields.io/badge/context-64K%20%2B%20MTP%20depth%202-8957e5)
![Deploy](https://img.shields.io/badge/deploy-one--click%20Windows-2ea043)
![License](https://img.shields.io/badge/license-MIT-555)

在**无独显轻薄本**上用**纯 CPU** 跑 Qwen4-35B-A3B（35B 总参 / 约 3B 激活 MoE）的完整配置：硬件基线、模型与引擎版本、每一行启动参数、实测数据、踩坑与回滚。

> **实测机器**：机械革命 15Pro（MECHREVO WUJIE Series）· AMD Ryzen AI 9 H365（10 核 20 线程，Zen 5）· 32GB DDR5-5600 双通道（理论 89.6 GB/s）· Radeon 880M 核显不参与计算 · Windows 11 x64
>
> **实测成绩**：**25.33 tok/s** 热态解码（Q4_K_M，64K 上下文，q8_0 KV，MTP depth 2，`-t 10`）· `pp512 84.35 tok/s` · `tg32 16.21 tok/s`（无 MTP 裸测）
>
> 只想跑起来：直接看下方「一键部署」。想核数据：看[实测数据](#实测数据)与 [`docs/BENCHMARK.md`](docs/BENCHMARK.md)。

---

## 一键部署（Windows 10/11 x64）

**要求**：Windows 10/11 x64、32GB 内存（建议双通道）、至少 45GB 可用 SSD、能访问 GitHub 与 Ollama 下载源。

```powershell
git clone https://github.com/moyanshuai/qwen4-35b-a3b-cpu-setup.git
cd qwen4-35b-a3b-cpu-setup
.\deploy.bat
```

不想装 Git：在仓库页点 **Code → Download ZIP**，解压后双击 `deploy.bat`。

`deploy.ps1` 会自动完成：

1. 检查物理内存与磁盘空间（不足会给出警告）；
2. 定位 Ollama；找不到时尝试用 `winget` 安装 `Ollama.Ollama`，并确保服务已启动；
3. 拉取 `qwen4:35b-a3b-q4_K_M`（约 36GB，已存在则跳过）；
4. 下载 CPU-only 的 `llama.cpp b13728` 并校验 SHA256；
5. 调用 `configs\start-qwen4-64k.ps1` 启动 9081，完成 96 token 热身并打印速度和草稿接受率。

首次下载总耗时取决于网速，通常 30–60 分钟；之后再次启动通常几十秒。常用参数：

```powershell
.\deploy.bat -Port 9081 -Threads 10 -Context 65536 -DraftMax 2
.\deploy.bat -LlamaDir "$HOME\llama.cpp"
.\deploy.bat -NoStart          # 只准备模型和引擎，不启动服务
.\deploy.bat -ForceLlama       # 强制重新下载/解压 llama.cpp
```

> 一键部署只针对 Windows x64（下载的是 `win-cpu-x64` 构建，依赖 Ollama Windows 版）。Linux / macOS 请按下方「快速开始」手动执行对应平台的 llama.cpp 构建。

---

## 为什么是这套配置

这台机器只有 10 个物理核和 89.6 GB/s 的双通道 DDR5-5600，瓶颈是**内存带宽**，不是算力。Qwen4-35B-A3B 的 4-bit 权重约 33.6 GiB，每生成 1 个 token 要读约 1.8–2.1 GB 权重；所以配置只围绕三件事：**少读字节、少占内存、提高每次前向的产出**。

- **Q4_K_M**：原版 Q4_K_M 的 MoE 专家层是 Q4_K（4.5 bpw），比 UD 动态量化的 Q5_K 专家层少读 22% 字节。2026-12-10 同场实测：原版 Q4_K_M 23.44 tok/s vs UD-Q4_K_M 去审查版 19.95 tok/s（+17.5%）；两者困惑度差异在误差范围内。
- **llama.cpp b13728**：CPU-only 构建自动加载 `ggml-cpu-zen4.dll`（Zen 5 AVX-512）。相比 b12977，端到端 MTP 路径 +4.2%–4.6%；裸 `llama-bench` 持平。
- **64K + q8_0 KV + `-fa auto`**：f16 KV 在 64K 会把权重挤出内存；q8_0 量化 KV 后 64K 是性价比拐点（KV 约 5–6 GB）。
- **`--spec-type draft-mtp --spec-draft-n-max 2`**：MTP 草稿头直接从主 GGUF 创建，**不需要额外草稿文件**。深度 2 最优；本机 b13728 草稿接受率 756/984 = 76.8%，把 16.2 tok/s 的裸解码抬到 25.33 tok/s。
- **`-t 10` + `-np 1`**：10 个物理核、不开 SMT；单槽独占 64K KV，避免多槽把 KV 切碎后长文报 `failed to find free space in the KV cache`。

## 硬件基线

| 项目 | 实测值 |
|---|---|
| 机型 | 机械革命 15Pro（MECHREVO WUJIE Series） |
| CPU | AMD Ryzen AI 9 H365，10 核 20 线程，24 MB L3，Zen 5，支持 AVX-512 |
| 核显 | Radeon 880M（**不参与计算**，llama.cpp 走 CPU backend） |
| 内存 | 2 × 16GB Micron CT16G56C46S5.M8D1，DDR5-5600，双通道 128-bit |
| 理论内存带宽 | 5600 MT/s × 8 B × 2 = **89.6 GB/s** |
| 磁盘 | NVMe SSD（模型与页面文件均放 SSD） |
| 系统 | Windows 11 x64，PowerShell 7（脚本兼容 5.1） |
| 电源 | 插电，高性能模式；测试时关闭其它大模型服务 |

> **注意**：32GB 内存是硬门槛。模型 33.60 GiB > 31.1 GB 可用内存，靠 mmap + 页面文件运行；空闲内存低于 4GB 时速度会明显下降。若 Windows 只识别到 16GB，先看[排障](docs/TROUBLESHOOTING.md#windows-只看到-16gb-内存)，通常是核显共享显存/VGM 占了另一半。

## 快速开始（手动分步）

### 1. 准备模型（Ollama 下载，llama.cpp 直接复用 blob）

```powershell
ollama pull qwen4:35b-a3b-q4_K_M
ollama show qwen4:35b-a3b-q4_K_M --modelfile
```

`qwen4:35b-a3b-q4_K_M` 的 blob 固定为：

```text
sha256-daea797ee6a0390bb39e5326cc8655400d2adaff038a9ef663991723546af1f5
```

大小 36,078,191,648 字节（33.60 GiB）。Ollama 默认放在 `%USERPROFILE%\.ollama\models\blobs\`；如果设置过 `OLLAMA_MODELS`，则在 `<OLLAMA_MODELS>\blobs\`。下面的启动脚本会自动在这两处寻找。

### 2. 准备 llama.cpp（CPU-only build）

```powershell
curl.exe -L -o llama-b13728.zip https://github.com/ggml-org/llama.cpp/releases/download/b13728/llama-b13728-bin-win-cpu-x64.zip
Expand-Archive .\llama-b13728.zip -DestinationPath $HOME\llama.cpp -Force
```

本仓库实测版本：`1.2.0-dev (build 13728, commit 3aac6b710)`，CPU backend 文件 `ggml-cpu-zen4.dll`。其它 CPU 上 llama.cpp 会自动加载匹配的 `ggml-cpu-*.dll`；这套参数（尤其 MTP 与 64K KV）建议用 b13728 或更新版本。

### 3. 启动

```powershell
pwsh -File configs\start-qwen4-64k.ps1 -LlamaDir $HOME\llama.cpp
```

也可以把 `llama.cpp` 文件夹放在仓库目录的同级位置、或设置 `QWEN4_LLAMA_DIR` 环境变量后双击 `configs\start-qwen4-64k.bat`。脚本会：找模型 → 启动 `llama-server.exe` → 等 `/health` → 发 96 token 热身 → 打印速度和草稿接受率。默认端口 `9081`，模型别名 `Qwen4-35B-A3B`。

OpenAI 兼容 API：

```powershell
curl.exe http://127.0.0.1:9081/v1/chat/completions `
  -H "Content-Type: application/json" `
  -d '{"model":"Qwen4-35B-A3B","messages":[{"role":"user","content":"你好"}],"max_tokens":512,"temperature":0.7}'
```

## 启动参数逐项说明

`configs/start-qwen4-64k.ps1` 生成的完整命令等价于：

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

| 参数 | 值 | 依据 / 备注 |
|---|---|---|
| `-t` | 10 | 10 个物理核，SMT 关闭。历史扫描：t8 16.06 / t9 16.55 / **t10 15.94–16.55** / t14 10.16 / t16 9.21（tok/s） |
| `-c` | 65536 | 64K 上下文；3D/长代码任务够用，KV 约 5–6 GB |
| `--cache-type-k/v` | q8_0 | 8-bit KV cache；64K 下比 f16 省一半左右内存 |
| `-fa` | auto | FlashAttention；长上下文必需 |
| `-np` | 1 | 单槽独占 64K KV；多槽平分 KV 会在长文时失败 |
| `--spec-type` | draft-mtp | 使用主 GGUF 自带的 MTP 层，无需 `-md` 草稿文件 |
| `--spec-draft-n-max` | 2 | 每步最多猜 2 token；本机实测 depth 2 最优 |
| `--temp / --top-p / --min-p / --top-k` | 0.7 / 0.95 / 0.05 / 20 | 实测基线，代码与中文任务稳定 |
| `--reasoning-format` | deepseek | 与客户端 `enable_thinking: false` 配合，抑制思考段膨胀 |

**关闭思考**：请求侧传 `"enable_thinking": false`（或使用支持该开关的客户端）。只保留 `--reasoning-format deepseek`，不要再叠加 `--reasoning-budget`、`--no-reasoning-preserve` 和客户端的 thinking 开关——四者同开会导致超长输出不停止。

## 实测数据

### 2026-12-27：b13728 vs b12977（同机、同题、同 seed）

**端到端**：65K 上下文 / q8_0 KV / `-fa auto` / MTP depth 2 / `-t 10` / 关思考；5 轮 × 1250 token，同题同 seed `20261210`，取第 3–5 轮均值。

| 引擎 | 第 1 轮 | 第 2 轮 | 第 3 轮 | 第 4 轮 | 第 5 轮 | 热态均值 | 草稿接受 |
|---|---:|---:|---:|---:|---:|---:|---:|
| b12977（run 1） | 20.78 | 24.42 | 24.32 | 23.99 | 24.36 | **24.22** | 735/1026 |
| b12977（run 2） | 20.34 | 24.18 | 24.49 | 24.46 | 24.17 | **24.37** | 738/1020 |
| **b13728** | 22.49 | 25.32 | 25.31 | 25.39 | 25.30 | **25.33** | **756/984（76.8%）** |

端到端提升：热态 **+4.2%–4.6%**；第 1 轮 **+8.2%–10.6%**。

**裸 llama-bench（关 MTP）**：`-fa on -ctk q8_0 -ctv q8_0 -t 10 -p 512 -n 32 -d 0,4096`，两次交替。

| 测试项 | b12977 均值 | b13728 均值 | 变化 |
|---|---:|---:|---:|
| `pp512` | 84.41 | 84.35 | −0.1% |
| `tg32` | 16.98 | 16.21 | −4.5% |
| `pp512 @ d4096` | 74.63 | 72.19 | −3.3% |
| `tg32 @ d4096` | 16.18 | 16.03 | −0.9% |

> 结论：提速来自 MTP 投机解码路径；裸解码持平（±3%–6% 属测试噪声）。`--moe-cache-fit` 在纯 CPU 下是 no-op（源码 `m.devs.empty()`），不用加。

### 2026-12-09 基线（b12977，历史数据）

| 场景 | 稳态速度 | 备注 |
|---|---:|---|
| 64K + q8_0 KV 短答 | 16.2 tok/s | 开启 MTP 前 |
| 长文 15,790 token | 14.86 tok/s | 全程平均，1275 行 / 42.5 KB |
| 预填充 4,468 token | 86.1 tok/s | 52.2 秒 |
| 预填充 12,356 token | 75.7 tok/s | 163.6 秒 |
| 装载耗时 | 70–90 秒 | 受磁盘缓存影响 |

完整表格、原始日志： [`docs/BENCHMARK.md`](docs/BENCHMARK.md)、[`data/benchmarks.csv`](data/benchmarks.csv)。

## 和 38 tok/s 的 Dell XPS 16 比，差在哪

| 对比项 | 本机 H365 | Dell XPS 16（DHH 记录） |
|---|---:|---:|
| 内存 | DDR5-5600 双通道，89.6 GB/s | LPDDR5X-9600 双通道，153.6 GB/s |
| CPU | 10 核 20 线程 | Core Ultra X9 388H，16 核（4P+8E+4LPE） |
| 内存容量 | 32GB | 64GB |
| 实测 | **25.33 tok/s**（开 MTP） | **38 tok/s**（prefill 461 tok/s，512K + vision） |

- 带宽比 **58%**，速度比 **67%**（25.33 / 38）；按带宽线性折算，这台 H365 的效率并不低。
- DHH 的 38 tok/s 是 X 用户转述（[原帖](https://x.com/ivan_bezdomny/status/2129825194512359865)、[agihunt 收录](https://agihunt.info/p/1a24f34a4e66224316d1d0472b3)），**未披露量化、引擎、是否开启 MTP、上下文填充长度**，也不是本仓库复现的数据；「512K + vision」是能力描述，不代表 512K 填满时测得 38。
- 本机 DDR5-5600 双通道的物理上限（4-bit、开 MTP）大约 **35–40 tok/s**；再往上需要 LPDDR5X-9600 / LPDDR6 / 256-bit 平台。

更多公开记录对照见 [`docs/BENCHMARK.md`](docs/BENCHMARK.md)。

## 常见坑

| 现象 | 原因 | 处理 |
|---|---|---|
| Windows 只看到 16GB 内存 | 880M 核显共享显存/VGM 占了另一半（例如同时跑核显模型） | 停掉核显模型/重置可变显存，确认可用内存回到 31GB 左右 |
| 速度只有 5–10 tok/s | 空闲内存不足，模型在页面文件里抖动 | 关掉 Ollama、WSL、浏览器大标签页等占用；确认空闲 ≥4GB |
| `failed to find free space in the KV cache` | 多槽平分 64K KV | 保持 `-np 1` |
| 长文/代码越生成越慢 | 上下文变长，KV 读取增加 | 正常；控制单轮长度，或把 `-c` 降到 32768 |
| MTP 反而变慢 | 草稿接受率低（<50%）或内存紧张 | 去掉 `--spec-type draft-mtp` 对比；或降到 `--spec-draft-n-max 1` |
| `couldn't bind HTTP server socket` | Windows 保留端口段占用 | 换端口；用 `netsh int ipv4 show excludedportrange protocol=tcp` 检查 |
| 首轮 8–12 tok/s，第二轮变快 | 第一轮在读冷页 + 建草稿上下文 | 脚本已做 96 token 热身；等第 2 轮后再测速 |

完整排障：[`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md)。

## 仓库结构

```text
.
├── README.md                 # 简体中文
├── README.en.md              # English
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── deploy.ps1                # 一键部署：Ollama + 模型 + llama.cpp + 启动
├── deploy.bat                # 双击包装
├── configs/
│   ├── start-qwen4-64k.ps1   # 参数化启动 + 健康检查 + 热身
│   └── start-qwen4-64k.bat   # 双击包装
├── docs/
│   ├── BENCHMARK.md / BENCHMARK.en.md
│   └── TROUBLESHOOTING.md / TROUBLESHOOTING.en.md
└── data/
    ├── benchmarks.csv        # 机器可读的测速表
    └── raw/                  # 端到端原始输出
```

## 复现要求与限制

1. **纯 CPU 口径**：使用 CPU-only 版 llama.cpp，不传 `-ngl`，核显不参与计算。
2. **内存**：建议 32GB 双通道 DDR5-5600 或更高；16GB 机器无法把 33.6 GiB 权重放进内存。
3. **一键部署仅支持 Windows x64**；Linux/macOS 请按手动步骤使用对应平台的 llama.cpp 构建。
4. **单机单次数据**：所有数字来自同一台 H365 笔记本，不同 BIOS、电源模式、后台负载、环境温度会有 ±3%–6% 波动。
5. **模型许可**：Qwen4-35B-A3B 模型权重遵循其上游模型许可（Apache 2.0）；本仓库只包含配置与脚本，不包含权重。

## License

[MIT](LICENSE) © 2026 moyanshuai