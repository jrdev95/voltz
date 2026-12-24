# Publica uma versão nova do Voltz: aumenta o número, compila Android, Windows e
# Linux (este no Ubuntu do WSL),
# envia o código e cria a versão no GitHub. Os apps instalados avisam sozinhos.
#
# Uso:  powershell -ExecutionPolicy Bypass -File installer\publicar.ps1 "O que mudou"
#       ... -Versao 1.1.0   para escolher o número (sem isso: 1.0.0 -> 1.0.1)
#       ... -SemLinux       para publicar sem o Linux
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Novidades,
    [string]$Versao,
    [switch]$SemLinux,
    [string]$Ubuntu = 'Ubuntu-24.04'
)
$ErrorActionPreference = 'Stop'
$repo = 'jrdev95/voltz'
$root = Split-Path $PSScriptRoot -Parent
$pubspec = Join-Path $root 'app\pubspec.yaml'
$dist = Join-Path $root 'dist'
$utf8 = New-Object System.Text.UTF8Encoding $false
Set-Location $root

function Run($exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Falhou: $exe $($arguments -join ' ')" }
}

# ---- Confere tudo ANTES de compilar, que demora ----
foreach ($c in 'git', 'flutter', 'gh') {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) {
        if ($c -eq 'gh') { throw 'Falta o GitHub CLI: winget install GitHub.cli  (depois abra outro terminal e rode: gh auth login)' }
        throw "O comando $c não foi encontrado no PATH."
    }
}
& gh auth status
if ($LASTEXITCODE -ne 0) { throw 'Entre no GitHub primeiro: gh auth login' }
if (-not (Test-Path 'app\android\key.properties')) {
    throw 'Falta a chave de assinatura: rode installer\criar-chave.ps1. Sem ela, os aparelhos recusam a atualização.'
}
if (-not (Test-Path 'google-login.json')) {
    throw 'Falta google-login.json na pasta do projeto: sem ele, a versão sairia sem o login com o Google. Baixe no Google Cloud (ver installer\LEIA-ME.md).'
}
if (-not $SemLinux) {
    if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) { throw 'Falta o WSL para compilar o Linux. Para publicar sem ele: -SemLinux' }
    & wsl -d $Ubuntu --cd $root -- bash installer/build-linux.sh --conferir
    if ($LASTEXITCODE -ne 0) { throw "O Linux não vai compilar no $Ubuntu (veja a mensagem acima). Para publicar sem ele: -SemLinux" }
}
if (Get-Process Voltz -ErrorAction SilentlyContinue) { throw 'Feche o Voltz antes de publicar.' }

$old = [IO.File]::ReadAllText($pubspec)
$m = [regex]::Match($old, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)')
if (-not $m.Success) { throw 'Não entendi a linha version: de app\pubspec.yaml.' }
$n = $m.Groups[1..4] | ForEach-Object { [int]$_.Value }
$current = [version]"$($n[0]).$($n[1]).$($n[2])"
if (-not $Versao) { $Versao = "$($n[0]).$($n[1]).$($n[2] + 1)" }
if ($Versao -notmatch '^\d+\.\d+\.\d+$') { throw 'A versão precisa ser como 1.2.0.' }
if ([version]$Versao -le $current) { throw "A versão $Versao precisa ser maior que a atual ($current)." }
$tag = "v$Versao"

# O código publicado precisa ser o mesmo que foi compilado.
$changes = @(& git status --porcelain)
if ($LASTEXITCODE -ne 0) { throw 'O git não respondeu nesta pasta.' }
if ($changes.Count -gt 0) {
    Write-Host 'Mudanças que vão junto nesta versão:' -ForegroundColor Yellow
    $changes | ForEach-Object { Write-Host "  $_" }
    if ((Read-Host 'Incluir tudo? (s/N)') -notmatch '^[sS]') { throw 'Cancelado. Nada foi publicado.' }
}

# ---- Compila com o número novo ----
$published = $false
try {
    $new = $old.Remove($m.Index, $m.Length).Insert($m.Index, "version: $Versao+$($n[3] + 1)")
    [IO.File]::WriteAllText($pubspec, $new, $utf8)

    & (Join-Path $PSScriptRoot 'build-android.ps1')
    & (Join-Path $PSScriptRoot 'build-windows.ps1')
    if (-not $SemLinux) { Run 'wsl' @('-d', $Ubuntu, '--cd', $root, '--', 'bash', 'installer/build-linux.sh') }

    # O que o app consulta: número, novidades e como conferir cada arquivo.
    $files = [ordered]@{}
    $upload = @()
    $names = [ordered]@{
        'android-arm64-v8a'   = "Voltz-$Versao-android-arm64-v8a.apk"
        'android-armeabi-v7a' = "Voltz-$Versao-android-armeabi-v7a.apk"
        'android-x86_64'      = "Voltz-$Versao-android-x86_64.apk"
        'windows'             = "Voltz-$Versao-windows-setup.exe"
    }
    if (-not $SemLinux) { $names['linux'] = "voltz-$Versao-linux-amd64.deb" }
    foreach ($key in $names.Keys) {
        $path = Join-Path $dist $names[$key]
        if (-not (Test-Path $path)) { throw "Não foi gerado: $path" }
        $files[$key] = [ordered]@{
            name   = $names[$key]
            size   = (Get-Item $path).Length
            sha256 = (Get-FileHash $path -Algorithm SHA256).Hash.ToLower()
        }
        $upload += $path
    }
    $upload += Join-Path $dist "Voltz-$Versao-windows-portatil.zip"
    if (-not $SemLinux) { $upload += Join-Path $dist "voltz-$Versao-linux-amd64.tar.gz" }
    $manifest = Join-Path $dist 'update.json'
    $json = [ordered]@{ version = $Versao; notes = $Novidades; files = $files } | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($manifest, $json, $utf8)
    $upload += $manifest
    $notes = Join-Path $dist 'novidades.txt'
    [IO.File]::WriteAllText($notes, $Novidades, $utf8)

    # ---- Publica ----
    Run 'git' @('add', '-A')
    # As novidades vão na descrição do commit. Por arquivo: o Windows PowerShell
    # estraga aspas e quebras de linha passadas direto a um programa.
    $message = Join-Path $dist 'commit.txt'
    [IO.File]::WriteAllText($message, "Voltz $Versao`n`n$($Novidades.Trim())`n", $utf8)
    Run 'git' @('commit', '-F', $message)
    $published = $true # daqui em diante, o número novo já está no histórico
    Run 'git' @('push', 'origin', 'HEAD')
    # Rascunho primeiro: os apps só enxergam a versão com todos os arquivos lá.
    $branch = (& git rev-parse HEAD).Trim()
    Run 'gh' (@('release', 'create', $tag) + $upload + @('--repo', $repo, '--target', $branch, '--title', "VoltzCine $Versao", '--notes-file', $notes, '--draft'))
    Run 'gh' @('release', 'edit', $tag, '--repo', $repo, '--draft=false', '--latest')
} catch {
    if (-not $published) { [IO.File]::WriteAllText($pubspec, $old, $utf8) }
    throw
}

# O GitHub pode levar uns minutos para apontar a versão nova como a mais
# recente. Até lá, os apps respondem que já estão atualizados.
Write-Host 'Esperando o GitHub mostrar a versão nova aos apps...'
$visible = $false
foreach ($i in 1..30) {
    try {
        $r = Invoke-WebRequest "https://github.com/$repo/releases/latest/download/update.json" -UseBasicParsing -TimeoutSec 15
        $text = if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { $r.Content }
        if (($text | ConvertFrom-Json).version -eq $Versao) { $visible = $true; break }
    } catch {
        # Ainda não respondeu: tenta de novo.
    }
    Start-Sleep -Seconds 10
}
# As versões anteriores continuam no GitHub: aqui fica só a atual. Um arquivo
# preso por outro programa não atrapalha; sai na próxima.
Get-ChildItem $dist -File -Filter 'Voltz-*' |
    Where-Object { $_.Name -match '^Voltz-\d+\.\d+\.\d+-' -and $_.Name -notlike "Voltz-$Versao-*" } |
    Remove-Item -ErrorAction SilentlyContinue

if (-not $visible) { Write-Host 'Ainda não apareceu. Está publicado; tente atualizar os apps daqui a alguns minutos.' -ForegroundColor Yellow }
Write-Host ''
Write-Host "VoltzCine $Versao publicado: https://github.com/$repo/releases/tag/$tag" -ForegroundColor Green
