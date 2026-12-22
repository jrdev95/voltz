# Mede a rolagem da Home com cada forma de desenhar e grava em
# _voltz-medicao\rolagem.jsonl. Leva uns 2 minutos; não mexa no mouse.
#   .\installer\medir-rolagem.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (Get-Process Voltz -ErrorAction SilentlyContinue) { throw 'Feche o Voltz Cine antes de medir.' }
Push-Location (Join-Path $root 'app')
try {
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'A compilação falhou.' }
} finally { Pop-Location }

$exe = Join-Path $root 'app\build\windows\x64\runner\Release\Voltz.exe'
$dir = Join-Path $root '_voltz-medicao'
New-Item -ItemType Directory -Force $dir | Out-Null
$file = Join-Path $dir 'rolagem.jsonl'
if (Test-Path $file) { Remove-Item $file }

$tests = [ordered]@{
    'lista-vazia'       = @('--vazia')
    'atual'             = @()
    'atual-equilibrada' = @('--equilibrada')
    'impeller'          = @('--impeller=sim')
}
$n = 0
foreach ($name in $tests.Keys) {
    $n++
    Write-Host "[$n/$($tests.Count)] $name"
    $arguments = @("--medir=`"$file`"", "--nome=$name") + $tests[$name]
    $p = Start-Process $exe -ArgumentList $arguments -PassThru
    if (-not $p.WaitForExit(60000)) {
        Write-Host '  não terminou; pulando.' -ForegroundColor Yellow
        $p.Kill()
        $p.WaitForExit()
    }
    Start-Sleep -Seconds 1
}
Write-Host "Pronto: $file" -ForegroundColor Green
