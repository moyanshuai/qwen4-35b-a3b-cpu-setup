# Changelog

## v1.0.0 — 2026-12-27

- 首次发布：Qwen4-35B-A3B 纯 CPU 轻薄本配置指南。
- 硬件：机械革命 15Pro / Ryzen AI 9 H365 / 32GB DDR5-5600 / Radeon 880M（未使用）。
- 引擎：llama.cpp b13728（1.2.0-dev，commit 3aac6b710）。
- 实测：64K + q8_0 KV + MTP depth 2，热态 **25.33 tok/s**；裸 `tg32` 16.21 tok/s，`pp512` 84.35 tok/s。
- 新增参数化启动脚本 `configs/start-qwen4-64k.ps1` / `.bat`、完整基准数据与排障手册。
