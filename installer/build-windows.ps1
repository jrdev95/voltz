# Gera o instalador e a versão portátil do Voltz para Windows.
# Uso:  powershell -ExecutionPolicy Bypass -File installer\build-windows.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'app'
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$version = ((Select-String -Path "$app\pubspec.yaml" -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)

function Run($exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Falhou: $exe $($arguments -join ' ')" }
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'O comando flutter não foi encontrado no PATH.'
}

if (Get-Process Voltz -ErrorAction SilentlyContinue) {
    throw 'Feche o Voltz antes de gerar o instalador.'
}

$out = Join-Path $app 'build\windows\x64\runner\Release'
# Sobras de compilações antigas (como o app.exe) iriam junto no instalador.
if (Test-Path $out) { Remove-Item $out -Recurse -Force }

Push-Location $app
try {
    Run 'flutter' @('pub', 'get')
    Run 'flutter' @('build', 'windows', '--release')
} finally { Pop-Location }
if (-not (Test-Path "$out\Voltz.exe")) { throw "Não achei $out\Voltz.exe" }

# Bibliotecas do Visual C++ ao lado do app: funciona em PCs que não as têm.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$crt = $null
if (Test-Path $vswhere) {
    $vs = & $vswhere -latest -products * -property installationPath
    if ($vs) {
        $crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory -ErrorAction SilentlyContinue |
            Sort-Object FullName | Select-Object -Last 1 -ExpandProperty FullName
    }
}
if (-not $crt) { $crt = "$env:SystemRoot\System32" }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
    Copy-Item (Join-Path $crt $dll) $out -Force
}

$zip = Join-Path $dist "Voltz-$version-windows-portatil.zip"
Compress-Archive -Path "$out\*" -DestinationPath $zip -Force
Write-Host "Versão portátil: $zip" -ForegroundColor Green

$iscc = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) {
    $cmd = Get-Command iscc -ErrorAction SilentlyContinue
    if ($cmd) { $iscc = $cmd.Source }
}
if (-not $iscc) {
    Write-Warning 'Falta o Inno Setup para criar o instalador. Instale e rode de novo:'
    Write-Host '  winget install JRSoftware.InnoSetup'
    exit 1
}
Run $iscc @('/Qp', "/DAppVersion=$version", "/DSourceDir=$out", (Join-Path $PSScriptRoot 'voltz.iss'))
Write-Host "Instalador: $dist\Voltz-$version-windows-setup.exe" -ForegroundColor Green
