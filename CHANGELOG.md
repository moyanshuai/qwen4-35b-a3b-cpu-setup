# Changelog

## v1.2.0 — 2026-12-27

- 文档双语化：新增 `README.en.md`、`docs/BENCHMARK.en.md`、`docs/TROUBLESHOOTING.en.md`；中文 README 与 docs 顶部增加语言切换链接。
- 启动脚本 `configs/start-qwen4-64k.ps1` 默认候选路径统一为 `$HOME` / `%LOCALAPPDATA%`，移除盘符示例；模型查找补充 `%LOCALAPPDATA%\Ollama\models\blobs`。
- 贡献指南说明中英文文档同步要求。

## v1.1.0 — 2026-12-27

- 新增根目录 `deploy.ps1` / `deploy.bat` 一键部署脚本：
  - 检查物理内存与磁盘空间；
  - 自动定位 Ollama，缺失时尝试用 `winget` 安装并确保服务启动；
  - 自动拉取 `qwen4:35b-a3b-q4_K_M`（已存在则跳过）；
  - 下载 CPU-only 的 `llama.cpp b13728` 并校验 SHA256；
  - 调用 `configs/start-qwen4-64k.ps1` 启动 9081 并完成 96 token 热身。
- README 增加「一键部署」章节与参数说明，仓库结构补充 `deploy.ps1` / `deploy.bat`。
- 手动步骤中的模型/引擎路径示例改为 `$HOME` 相对写法。

## v1.0.0 — 2026-12-27

- 首次发布：Qwen4-35B-A3B 纯 CPU 轻薄本配置指南。
- 硬件：机械革命 15Pro / Ryzen AI 9 H365 / 32GB DDR5-5600 / Radeon 880M（未使用）。
- 引擎：llama.cpp b13728（1.2.0-dev，commit 3aac6b710）。
- 实测：64K + q8_0 KV + MTP depth 2，热态 **25.33 tok/s**；裸 `tg32` 16.21 tok/s，`pp512` 84.35 tok/s。
- 新增参数化启动脚本 `configs/start-qwen4-64k.ps1` / `.bat`、完整基准数据与排障手册。