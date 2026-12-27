#Requires -Version 5.1
<#
.SYNOPSIS
  启动 Qwen4-35B-A3B 纯 CPU 推理（64K + q8_0 KV + MTP depth 2）。

.DESCRIPTION
  自动定位 llama.cpp 与 Qwen4-35B-A3B Q4_K_M 权重（Ollama blob 或 -ModelPath），
  启动 llama-server、等待健康检查、做 96 token 热身并打印速度和草稿接受率。

.PARAMETER LlamaDir
  含 llama-server.exe 的目录；也可通过环境变量 QWEN4_LLAMA_DIR 指定。

.PARAMETER ModelPath
  Qwen4-35B-A3B Q4_K_M 的 GGUF/blob 路径；也可通过 QWEN4_MODEL 指定。

.EXAMPLE
  pwsh -File .\start-qwen4-64k.ps1 -LlamaDir $HOME\llama.cpp
#>
[CmdletBinding()]
param(
    [string]$LlamaDir,
    [string]$ModelPath,
    [int]$Port = 9081,
    [int]$Threads = 10,
    [int]$Context = 65536,
    [int]$DraftMax = 2,
    [string]$Alias = 'Qwen4-35B-A3B',
    [int]$TimeoutSec = 300,
    [switch]$NoWarmup
)

$ErrorActionPreference = 'Stop'
$ModelBlobName = 'sha256-daea797ee6a0390bb39e5326cc8655400d2adaff038a9ef663991723546af1f5'

function Resolve-LlamaDir {
    param([string]$Requested)
    $candidates = @()
    if ($Requested) { $candidates += $Requested }
    if ($env:QWEN4_LLAMA_DIR) { $candidates += $env:QWEN4_LLAMA_DIR }
    $candidates += @(
        (Join-Path (Split-Path $PSScriptRoot -Parent) 'llama.cpp'),
        (Join-Path $HOME 'llama.cpp'),
        (Join-Path $env:LOCALAPPDATA 'llama.cpp')
    )
    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'llama-server.exe'))) {
            return (Resolve-Path -LiteralPath $dir).Path
        }
    }
    throw '找不到 llama-server.exe。请传入 -LlamaDir，或设置环境变量 QWEN4_LLAMA_DIR。'
}

function Resolve-ModelPath {
    param([string]$Requested)
    $candidates = @()
    if ($Requested) { $candidates += $Requested }
    if ($env:QWEN4_MODEL) { $candidates += $env:QWEN4_MODEL }
    if ($env:OLLAMA_MODELS) { $candidates += (Join-Path $env:OLLAMA_MODELS (Join-Path 'blobs' $ModelBlobName)) }
    $candidates += @(
        (Join-Path $HOME (Join-Path '.ollama\models\blobs' $ModelBlobName)),
        (Join-Path $env:LOCALAPPDATA (Join-Path 'Ollama\models\blobs' $ModelBlobName))
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            return (Resolve-Path -LiteralPath $p).Path
        }
    }
    throw '找不到 Qwen4-35B-A3B Q4_K_M 权重。请先运行 ollama pull qwen4:35b-a3b-q4_K_M，或用 -ModelPath / 环境变量 QWEN4_MODEL 指定 GGUF 路径。'
}

$llamaDir = Resolve-LlamaDir -Requested $LlamaDir
$modelPath = Resolve-ModelPath -Requested $ModelPath
$exe = Join-Path $llamaDir 'llama-server.exe'

$listeners = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
if ($listeners) {
    $listener = @($listeners)[0]
    $owner = Get-Process -Id $listener.OwningProcess -ErrorAction SilentlyContinue
    if ($owner -and $owner.ProcessName -eq 'llama-server') {
        Write-Host "[1/4] 停止端口 $Port 上已有的 llama-server (PID $($owner.Id))"
        Stop-Process -Id $owner.Id -Force
        Start-Sleep -Seconds 2
    } else {
        throw "端口 $Port 被进程 $($listener.OwningProcess) 占用。请换 -Port，或先停掉该进程。"
    }
}

Write-Host "[2/4] 启动 llama-server：$exe"
Write-Host "      模型：$modelPath"
$argList = @(
    '-m', $modelPath,
    '--alias', $Alias,
    '-t', "$Threads",
    '-c', "$Context",
    '-np', '1',
    '--cache-type-k', 'q8_0',
    '--cache-type-v', 'q8_0',
    '-fa', 'auto',
    '--spec-type', 'draft-mtp',
    '--spec-draft-n-max', "$DraftMax",
    '--temp', '0.7',
    '--top-p', '0.95',
    '--min-p', '0.05',
    '--top-k', '20',
    '--reasoning-format', 'deepseek',
    '--host', '127.0.0.1',
    '--port', "$Port"
)
$quotedArgs = $argList | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }

$logDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$outLog = Join-Path $logDir 'llama-server.out.log'
$errLog = Join-Path $logDir 'llama-server.err.log'
$proc = Start-Process -FilePath $exe -ArgumentList ($quotedArgs -join ' ') -PassThru -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog

$ready = $false
$loops = [math]::Max(1, [math]::Ceiling($TimeoutSec / 2))
for ($i = 0; $i -lt $loops; $i++) {
    Start-Sleep -Seconds 2
    if ($proc.HasExited) { throw "llama-server 提前退出（exit $($proc.ExitCode)）。查看日志：$errLog" }
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 3
        if ($health.status -eq 'ok') { $ready = $true; break }
    } catch { }
}
if (-not $ready) { throw "等待模型加载超时（${TimeoutSec}s）。查看日志：$errLog" }

if (-not $NoWarmup) {
    Write-Host '[3/4] 热身 96 token ...'
    $body = '{"prompt":"Hello","n_predict":96,"temperature":0.7,"stream":false,"cache_prompt":false}'
    $r = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/completion" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 300
    $gen = [math]::Round($r.timings.predicted_per_second, 2)
    Write-Host ("      热身 {0} tok/s | 草稿接受 {1}/{2}" -f $gen, $r.timings.draft_n_accepted, $r.timings.draft_n)
}

Write-Host "[4/4] 就绪：http://127.0.0.1:$Port | 别名：$Alias | PID：$($proc.Id)"
Write-Host "      日志：$errLog"