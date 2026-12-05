# Cài Cabinet Agent cho SketchUp bằng liên kết (junction): sau này chỉ cần `git pull` là cập nhật.
# Chạy: powershell -ExecutionPolicy Bypass -File tools\install.ps1 [-Version 2024]
param([string]$Version = "")
$src = Join-Path $PSScriptRoot "..\src" | Resolve-Path
$root = Join-Path $env:APPDATA "SketchUp"
if (-not $Version) {
  $Version = (Get-ChildItem $root -Directory | Where-Object Name -match "SketchUp \d{4}" | Sort-Object Name | Select-Object -Last 1).Name -replace "SketchUp ", ""
}
$plugins = Join-Path $root "SketchUp $Version\SketchUp\Plugins"
New-Item -ItemType Directory -Force -Path $plugins | Out-Null
Copy-Item (Join-Path $src "cabinet_agent.rb") $plugins -Force
$link = Join-Path $plugins "cabinet_agent"
if (Test-Path $link) { cmd /c rmdir "$link" | Out-Null }
cmd /c mklink /J "$link" (Join-Path $src "cabinet_agent") | Out-Null
Write-Host "Đã cài vào $plugins. Khởi động lại SketchUp."
