# 参与贡献

欢迎补充不同硬件、llama.cpp 版本或参数组合下的 Qwen4-35B-A3B 纯 CPU 实测。

## 提交测速记录

请开 Issue（使用“提交测速/配置报告”模板）或直接改 [`data/benchmarks.csv`](data/benchmarks.csv) 发 PR。最低要求：

1. 机型、CPU、核显（是否参与）、内存容量/频率/通道、电源模式；
2. 模型文件名、大小、量化与 SHA256（若可得）；
3. llama.cpp 版本 / build / commit（`llama-server.exe --version`）；
4. 完整启动命令；
5. 端到端 tok/s 明确写：是否开 MTP、上下文长度、第几轮、是否关思考；
6. 裸 `llama-bench` 数据请贴原始表（`pp512 / tg32 / d4096`）；
7. 原始日志或输出片段。

## 纯 CPU 口径

- 不传 `-ngl`，不使用 Vulkan / CUDA / ROCm 卸载；
- 如有混合卸载对照，请单独标注“非纯 CPU”；
- 报告时注明是否有其它模型/服务在后台运行。

## 代码与文档

- 脚本保持 PowerShell 5.1 兼容，不引入第三方依赖；
- 不要提交模型权重、个人路径、API key 或 token；
- 文档提供中文和英文两个版本（`README.md` / `README.en.md`、`docs/*.md` / `docs/*.en.md`），修改时请同步两边；命令与参数保持英文原样。