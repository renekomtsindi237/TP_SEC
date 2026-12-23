<#
Rejoue sur NOTRE propre environnement toutes les vérifications de sécurité du bloc 4 et écrit les rapports dans docs/rapports/.
Prérequis : la pile Docker tourne (docker compose up -d), Python avec httpx pyotp pynacl cryptography, Node 20+.
  .\scripts\attaques.ps1 [-Apk mobile\build\app\outputs\flutter-apk\app-release.apk]
#>
param([string]$Apk = "mobile\build\app\outputs\flutter-apk\app-release.apk", [string]$Api = "http://localhost:8000")
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("sentinelle-attaques-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work | Out-Null
$compose = Join-Path $root 'docker-compose.yml'
$out = Join-Path $root 'docs\rapports'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$status = 0
try {
  # Identifiants de l'administrateur de démonstration (la copie est supprimée à la fin)
  docker compose -f $compose cp api:/data/demo.json (Join-Path $work 'demo.json') | Out-Null
  docker compose -f $compose cp api:/data/secrets.env (Join-Path $work 'secrets.env') | Out-Null

  Write-Host "`n== 1. Chiffrement du navigateur contre les vecteurs de l'application (Node)"
  node --test (Join-Path $root 'referent\tests\crypto.test.mjs'); if ($LASTEXITCODE) { $status = 1 }

  Write-Host "`n== 2. Attaques contre le serveur en marche ($Api)"
  python (Join-Path $root 'backend\tools\attack_suite.py') --api $Api --demo-json (Join-Path $work 'demo.json') `
    --docker-compose $compose --report (Join-Path $out 'attaques-serveur.md'); if ($LASTEXITCODE) { $status = 1 }

  $apkPath = Join-Path $root $Apk
  if (Test-Path $apkPath) {
    Write-Host "`n== 3. Examen statique de l'application installée"
    python (Join-Path $root 'backend\tools\apk_audit.py') $apkPath --demo-json (Join-Path $work 'demo.json') `
      --report (Join-Path $out 'apk.md'); if ($LASTEXITCODE) { $status = 1 }
  } else { Write-Host "`n== 3. APK absent ($apkPath) : examen ignoré" }
} finally {
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue   # contient des secrets de démonstration
}
Write-Host "`nRapports : $out"
exit $status
