# PHA & Explorer — execução automatizada no Windows com Gemini
# Coloque este arquivo na raiz do projeto, ao lado de package.json e da pasta backend.

[CmdletBinding()]
param(
    [string]$Model = "",
    [int]$FrontendPort = 3000,
    [int]$BackendPort = 5001,
    [switch]$SkipInstall
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

function Fail([string]$Message) {
    Write-Host "ERRO: $Message" -ForegroundColor Red
    Read-Host "Pressione Enter para sair"
    exit 1
}

function Require-Command([string]$Name, [string]$InstallHint) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        Fail "$Name não foi encontrado. $InstallHint"
    }
}

function Test-Http([string]$Url) {
    try {
        Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 5 | Out-Null
        return $true
    } catch {
        return $false
    }
}

Write-Host "==============================================" -ForegroundColor Cyan
Write-Host " PHA & Explorer + Gemini" -ForegroundColor Cyan
Write-Host "==============================================" -ForegroundColor Cyan
Write-Host "Projeto: $ProjectRoot"

if (-not (Test-Path (Join-Path $ProjectRoot "package.json"))) {
    Fail "package.json não foi encontrado. Coloque este script na raiz do projeto."
}
if (-not (Test-Path (Join-Path $ProjectRoot "backend\app.py"))) {
    Fail "backend\app.py não foi encontrado. Coloque este script na raiz do projeto."
}

Require-Command "python" "Instale o Python 3.11 ou 3.12 em https://www.python.org/downloads/ e marque 'Add Python to PATH'."
Require-Command "pnpm" "Instale o Node.js em https://nodejs.org/ e depois execute: npm install -g pnpm"

# Lê as variáveis GEMINI_* do arquivo .env (se existir) sem sobrescrever as já definidas.
$EnvFile = Join-Path $ProjectRoot ".env"
if (Test-Path $EnvFile) {
    foreach ($line in Get-Content $EnvFile) {
        if ($line -match '^\s*(GEMINI_[A-Z_]+)\s*=\s*(.*?)\s*$') {
            $name = $Matches[1]
            $value = $Matches[2].Trim('"', "'")
            if ($value -and -not [Environment]::GetEnvironmentVariable($name)) {
                [Environment]::SetEnvironmentVariable($name, $value, "Process")
            }
        }
    }
}
if ($Model) { $env:GEMINI_MODEL = $Model }
if (-not $env:GEMINI_API_KEY) {
    Write-Host "Aviso: GEMINI_API_KEY não definida. O chat usará só a base local." -ForegroundColor Yellow
}

$VenvPython = Join-Path $ProjectRoot ".venv\Scripts\python.exe"
if (-not (Test-Path $VenvPython)) {
    Write-Host "Criando ambiente virtual Python..." -ForegroundColor Yellow
    & python -m venv (Join-Path $ProjectRoot ".venv")
    if ($LASTEXITCODE -ne 0) { Fail "Falha ao criar o ambiente virtual Python." }
}

if (-not $SkipInstall) {
    Write-Host "Instalando dependências Python..." -ForegroundColor Yellow
    & $VenvPython -m pip install -r (Join-Path $ProjectRoot "backend\requirements.txt")
    if ($LASTEXITCODE -ne 0) { Fail "Falha ao instalar as dependências Python." }

    Write-Host "Instalando dependências JavaScript..." -ForegroundColor Yellow
    & pnpm install
    if ($LASTEXITCODE -ne 0) { Fail "Falha ao executar pnpm install." }
}

$env:ALLOWED_ORIGINS = "http://localhost:$FrontendPort"

$FrontendCommand = "& pnpm dev --host 127.0.0.1 --port $FrontendPort"

Write-Host "Iniciando backend Flask na porta $BackendPort..." -ForegroundColor Yellow
Start-Process -FilePath $VenvPython -ArgumentList @(
    "-m", "flask",
    "--app", "backend.app:create_app()",
    "run",
    "--host", "127.0.0.1",
    "--port", "$BackendPort"
) -WorkingDirectory $ProjectRoot

Start-Sleep -Seconds 3
if (-not (Test-Http "http://127.0.0.1:$BackendPort/api/assistant/health")) {
    Write-Host "Aviso: o backend ainda não respondeu. Confira a janela do backend." -ForegroundColor Yellow
}

Write-Host "Iniciando frontend na porta $FrontendPort..." -ForegroundColor Yellow
Start-Process -FilePath "powershell.exe" -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-Command", $FrontendCommand -WorkingDirectory $ProjectRoot

Start-Sleep -Seconds 5
Start-Process "http://localhost:$FrontendPort"

Write-Host "" 
Write-Host "Tudo foi iniciado." -ForegroundColor Green
Write-Host "Frontend: http://localhost:$FrontendPort"
Write-Host "Backend:  http://127.0.0.1:$BackendPort/api/assistant/health"
Write-Host "Feche as janelas do backend e frontend para encerrar os processos."
Read-Host "Pressione Enter para fechar esta janela"
