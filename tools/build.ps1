# Đóng gói file .rbz để cài qua Extension Manager
$src = Join-Path $PSScriptRoot "..\src" | Resolve-Path
$dist = Join-Path $PSScriptRoot "..\dist"
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$zip = Join-Path $dist "cabinet_agent.zip"
Remove-Item $zip, (Join-Path $dist "cabinet_agent.rbz") -ErrorAction SilentlyContinue
Compress-Archive -Path (Join-Path $src "*") -DestinationPath $zip
Rename-Item $zip "cabinet_agent.rbz"
Write-Host "Đã tạo dist\cabinet_agent.rbz"
