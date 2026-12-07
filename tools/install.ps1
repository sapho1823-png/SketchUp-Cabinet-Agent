# Cài Cabinet Agent cho SketchUp bằng liên kết (junction): sau này chỉ cần `git pull` là cập nhật.
# Chạy: powershell -ExecutionPolicy Bypass -File tools\install.ps1 [-Version 2024]
# Không ghi -Version: lấy bản SketchUp đang mở; nếu không có thì bản mới nhất đã cài.
param([string]$Version = "")
$src = Join-Path $PSScriptRoot "..\src" | Resolve-Path
$root = Join-Path $env:APPDATA "SketchUp"
if (-not $Version) {
  $running = Get-Process SketchUp -ErrorAction SilentlyContinue | Where-Object Path | Select-Object -First 1
  if ($running -and $running.Path -match "(20\d{2})") { $Version = $Matches[1] }
}
if (-not $Version) {
  $Version = (Get-ChildItem $root -Directory | Where-Object Name -match "^SketchUp \d{4}$" | Sort-Object Name | Select-Object -Last 1).Name -replace "SketchUp ", ""
}
$plugins = Join-Path $root "SketchUp $Version\SketchUp\Plugins"
New-Item -ItemType Directory -Force -Path $plugins | Out-Null
Copy-Item (Join-Path $src "cabinet_agent.rb") $plugins -Force
$link = Join-Path $plugins "cabinet_agent"
if (Test-Path $link) { cmd /c rmdir "$link" | Out-Null }
cmd /c mklink /J "$link" (Join-Path $src "cabinet_agent") | Out-Null
if (-not (Test-Path (Join-Path $link "main.rb"))) { Write-Error "Tạo liên kết thất bại: $link"; exit 1 }
Write-Host "Đã cài Cabinet Agent vào SketchUp $Version ($plugins). Khởi động lại SketchUp."
