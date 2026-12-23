<#
 Prépare un essai complet sur BlueStacks : serveur + console dans Docker, APK de débogage pointant sur
 l'adresse de ce PC, puis installation via adb si BlueStacks l'accepte.

   powershell -ExecutionPolicy Bypass -File scripts\bluestacks.ps1            # tout faire
   powershell -ExecutionPolicy Bypass -File scripts\bluestacks.ps1 -Ip 192.168.1.20
   powershell -ExecutionPolicy Bypass -File scripts\bluestacks.ps1 -SkipInstall   # APK seulement

 Dans BlueStacks, activer l'ADB : Paramètres > Avancé > « Android Debug Bridge » (port 5555 par défaut).
 Sinon, glisser-déposer mobile\build\app\outputs\flutter-apk\app-debug.apk dans la fenêtre BlueStacks.
#>
param([string]$Ip, [int]$AdbPort = 5555, [switch]$SkipInstall, [switch]$SkipDocker)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot

if (-not $Ip) {
  $cands = Get-NetIPAddress -AddressFamily IPv4 | Where-Object {
    $_.IPAddress -match '^(192\.168|10\.)' -and $_.InterfaceAlias -notmatch 'vEthernet|VirtualBox|VMware|Loopback|WSL|Docker' -and $_.IPAddress -notmatch '^192\.168\.56\.'
  }
  $Ip = ($cands | Select-Object -First 1).IPAddress
  if (-not $Ip) { throw "Adresse du PC introuvable : relancer avec -Ip <adresse>." }
}
Write-Host "Adresse utilisée par l'émulateur : $Ip"

if (-not $SkipDocker) {
  Push-Location $root; docker compose up -d --build; Pop-Location
}

Push-Location (Join-Path $root 'mobile')
flutter build apk --debug --dart-define="API_URL=http://${Ip}:8000"
Pop-Location
$apk = Join-Path $root 'mobile\build\app\outputs\flutter-apk\app-debug.apk'
Write-Host "APK : $apk"

if (-not $SkipInstall) {
  $adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
  if (-not $adb) { $adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" }
  if (-not (Test-Path $adb)) { $adb = 'C:\Program Files\BlueStacks_nxt\HD-Adb.exe' }
  & $adb connect "127.0.0.1:$AdbPort" | Out-Host
  & $adb -s "127.0.0.1:$AdbPort" install -r $apk | Out-Host
  # Format smartphone (portrait). Appliqué après l'installation (sinon BlueStacks l'oublie). Retour à l'état d'origine : adb shell wm size reset ; wm density reset
  & $adb -s "127.0.0.1:$AdbPort" shell wm size 1080x1920 | Out-Host
  & $adb -s "127.0.0.1:$AdbPort" shell wm density 420 | Out-Host
}

$demo = docker compose -f (Join-Path $root 'docker-compose.yml') exec -T api cat /data/demo.json | ConvertFrom-Json
Write-Host ""
Write-Host "Espace du référent : http://localhost:8080   (bouton « compte de démonstration »)  ·  administration : http://localhost:8080/admin"
Write-Host "Code d'établissement à saisir dans l'application : $($demo.join_code)"
Write-Host "Empreinte à comparer :                              $($demo.referent.fingerprint)"
Write-Host "Si l'application n'atteint pas le serveur : autoriser le port 8000 dans le pare-feu Windows"
Write-Host "  (PowerShell administrateur) New-NetFirewallRule -DisplayName Sentinelle-demo -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow -Profile Private"
