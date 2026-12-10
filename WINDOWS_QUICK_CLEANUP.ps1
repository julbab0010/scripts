REM Created by Julbab0010
REM QUICK SYSTEM CLEANUP


Write-Host "Starting cleanup..."

# User temp
Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue

# Windows temp
Remove-Item "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue

# Recycle bin
Clear-RecycleBin -Force -ErrorAction SilentlyContinue

# Windows Update cache
Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
Remove-Item "C:\Windows\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
Start-Service wuauserv

Write-Host "Cleanup complete."