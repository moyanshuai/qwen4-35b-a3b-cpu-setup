#Requires -Version 5.1
<#
.SYNOPSIS
  一键部署 Qwen4-35B-A3B 纯 CPU 推理（Windows 10/11 x64）。

.DESCRIPTION
  依次完成：
  1) 检查物理内存与磁盘空间，定位 Ollama（缺失时尝试用 winget 安装）
  2) 拉取 qwen4:35b-a3b-q4_K_M（已存在则跳过）
  3) 下载 llama.cpp b13728 CPU-only 并校验 SHA256
  4) 调用 configs\start-qwen4-64k.ps1 启动 9081 并热身

.PARAMETER LlamaDir
  llama.cpp 安装目录，默认 $HOME\llama.cpp。

.PARAMETER Port
  服务端口，默认 9081。

.PARAMETER ForceLlama
  即使已有 llama-server.exe 也重新下载解压。

.PARAMETER SkipModelPull
  跳过 ollama pull（模型已准备好时使用）。

.PARAMETER NoStart
  只准备模型与引擎，不启动服务。

.EXAMPLE
  .\deploy.bat
  powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -Port 9081
#>
[CmdletBinding()]
param(
    [string]$LlamaDir = (Join-Path $HOME 'llama.cpp'),
    [int]$Port = 9081,
    [int]$Threads = 10,
    [int]$Context = 65536,
    [int]$DraftMax = 2,
    [switch]$ForceLlama,
    [switch]$SkipModelPull,
    [switch]$NoStart
)

$ErrorActionPreference = 'Stop'
$ModelName = 'qwen4:35b-a3b-q4_K_M'
$ModelBlob = 'sha256-daea797ee6a0390bb39e5326cc8655400d2adaff038a9ef663991723546af1f5'
$LlamaBuild = 'b13728'
$LlamaZipUrl = "https://github.com/ggml-org/llama.cpp/releases/download/$LlamaBuild/llama-$LlamaBuild-bin-win-cpu-x64.zip"
$LlamaZipSha256 = '3E924E1CDF2BBCD260E8E3083F9F16CFFE32E405C8A1C4CBBB6E6231CF2DF139'

function Write-Step([string]$Text) { Write-Host "`n==> $Text" -ForegroundColor Cyan }

function Test-DiskSpace([string]$Path, [double]$NeedGB) {
    try {
        $full = Join-Path $Path 'x'
        $root = [IO.Path]::GetPathRoot($full)
        $name = $root.TrimEnd('\').TrimEnd(':')
        $drive = Get-PSDrive -Name $name -ErrorAction Stop
        $freeGB = [math]::Round($drive.Free / 1GB, 1)
        if ($freeGB -lt $NeedGB) { Write-Warning "磁盘 ${root} 仅剩 $freeGB GB（建议 >= $NeedGB GB）。" }
        else { Write-Host "磁盘 ${root} 可用 $freeGB GB" }
    } catch { }
}

function Find-OllamaExe {
    $cmd = Get-Command ollama.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'),
        (Join-Path $env:ProgramFiles 'Ollama\ollama.exe')
    )
    foreach ($p in $candidates) { if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}

function Install-OllamaIfMissing {
    $exe = Find-OllamaExe
    if ($exe) { return $exe }
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) {
        throw '未找到 Ollama，也未找到 winget。请先安装 Ollama（https://ollama.com/download）后重新运行本脚本。'
    }
    Write-Host '未找到 Ollama，尝试通过 winget 安装 Ollama.Ollama ...'
    & $winget.Source install --id Ollama.Ollama -e --accept-source-agreements --accept-package-agreements
    $exe = Find-OllamaExe
    if (-not $exe) { throw 'Ollama 安装后仍未找到 ollama.exe。请手动安装后重新运行本脚本。' }
    return $exe
}

function Ensure-OllamaRunning([string]$OllamaExe) {
    & $OllamaExe list *> $null
    if ($LASTEXITCODE -eq 0) { return }
    Write-Host 'Ollama 服务未运行，正在启动 ...'
    $dir = Split-Path -Parent $OllamaExe
    $app = Join-Path $dir 'ollama app.exe'
    if (Test-Path -LiteralPath $app) {
        Start-Process -FilePath $app -WindowStyle Hidden
    } else {
        Start-Process -FilePath $OllamaExe -ArgumentList 'serve' -WindowStyle Hidden
    }
    for ($i = 0; $i -lt 15; $i++) {
        Start-Sleep -Seconds 2
        & $OllamaExe list *> $null
        if ($LASTEXITCODE -eq 0) { return }
    }
    throw 'Ollama 服务启动超时。请手动启动 Ollama 后重新运行本脚本。'
}

function Find-Qwen4Model([string]$OllamaExe) {
    $candidates = @()
    if ($env:OLLAMA_MODELS) {
        $candidates += (Join-Path $env:OLLAMA_MODELS (Join-Path 'blobs' $ModelBlob))
    }
    $candidates += @(
        (Join-Path $HOME (Join-Path '.ollama\models\blobs' $ModelBlob)),
        (Join-Path $env:LOCALAPPDATA (Join-Path 'Ollama\models\blobs' $ModelBlob))
    )
    if ($OllamaExe) {
        try {
            $modelfile = & $OllamaExe show $ModelName --modelfile 2>$null
            foreach ($line in @($modelfile)) {
                if ($line -match '^FROM\s+(.+)\s*$') {
                    $from = $Matches[1].Trim().Trim('"')
                    if ($from -and (Test-Path -LiteralPath $from)) { $candidates += $from }
                }
            }
        } catch { }
    }
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) { return (Resolve-Path -LiteralPath $p).Path }
    }
    return $null
}

function Ensure-LlamaCpp([string]$Dir, [switch]$Force) {
    $existing = $null
    if (Test-Path -LiteralPath $Dir) {
        $existing = Get-ChildItem -LiteralPath $Dir -Filter 'llama-server.exe' -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if ($existing -and -not $Force) {
        Write-Host "已检测到 llama-server.exe：$($existing.FullName)（跳过下载；需要更新请加 -ForceLlama）"
        return $existing.DirectoryName
    }

    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $zip = Join-Path $env:TEMP "llama-$LlamaBuild-bin-win-cpu-x64.zip"
    if ($Force -or -not (Test-Path -LiteralPath $zip)) {
        Write-Host "下载 llama.cpp $LlamaBuild（CPU-only）..."
        Invoke-WebRequest -Uri $LlamaZipUrl -OutFile $zip -UseBasicParsing
    }

    $actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actual -ne $LlamaZipSha256) {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        throw "llama.cpp 压缩包 SHA256 不匹配（期望 $LlamaZipSha256，实际 $actual）。已删除临时文件，请重试。"
    }

    Write-Host 'SHA256 校验通过，解压 ...'
    Expand-Archive -LiteralPath $zip -DestinationPath $Dir -Force
    $server = Get-ChildItem -LiteralPath $Dir -Filter 'llama-server.exe' -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $server) { throw "解压后找不到 llama-server.exe：$Dir" }
    return $server.DirectoryName
}

Write-Host 'Qwen4-35B-A3B 纯 CPU 一键部署（Windows）'
$ramGB = 0
try { $ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1) } catch { }
if ($ramGB -gt 0 -and $ramGB -lt 30) {
    Write-Warning "检测到物理内存 $ramGB GB；本模型 33.6 GiB，建议 32GB 双通道。内存不足会严重变慢，甚至无法加载。"
} elseif ($ramGB -gt 0) {
    Write-Host "物理内存：$ramGB GB"
}
Test-DiskSpace -Path $LlamaDir -NeedGB 45

Write-Step '1/4 准备 Ollama'
$ollamaExe = Install-OllamaIfMissing
Ensure-OllamaRunning -OllamaExe $ollamaExe
Write-Host "Ollama: $ollamaExe"

Write-Step '2/4 准备模型 qwen4:35b-a3b-q4_K_M'
$modelPath = Find-Qwen4Model -OllamaExe $ollamaExe
if ($modelPath) {
    Write-Host "模型已存在：$modelPath"
} else {
    if ($SkipModelPull) { throw '未找到模型 blob，且指定了 -SkipModelPull。请先运行 ollama pull qwen4:35b-a3b-q4_K_M。' }
    Write-Host '拉取模型（首次约 36GB，取决于网速可能需要 30-60 分钟）...'
    & $ollamaExe pull $ModelName
    if ($LASTEXITCODE -ne 0) { throw "ollama pull 失败（exit $LASTEXITCODE）。" }
    $modelPath = Find-Qwen4Model -OllamaExe $ollamaExe
    if (-not $modelPath) { throw 'ollama pull 完成，但仍找不到 Qwen4-35B-A3B Q4_K_M 的 blob。请检查 OLLAMA_MODELS 或 ollama show ... --modelfile。' }
    Write-Host "模型已就绪：$modelPath"
}

Write-Step '3/4 准备 llama.cpp b13728（CPU-only）'
$resolvedLlamaDir = Ensure-LlamaCpp -Dir $LlamaDir -Force:$ForceLlama
Write-Host "llama.cpp: $resolvedLlamaDir"

if ($NoStart) {
    Write-Host '已指定 -NoStart，模型与引擎准备完成。'
    return
}

Write-Step '4/4 启动并热身'
$startScript = Join-Path $PSScriptRoot 'configs\start-qwen4-64k.ps1'
if (-not (Test-Path -LiteralPath $startScript)) { throw "找不到启动脚本：$startScript。请从完整仓库目录运行。" }
& $startScript -LlamaDir $resolvedLlamaDir -ModelPath $modelPath -Port $Port -Threads $Threads -Context $Context -DraftMax $DraftMax
