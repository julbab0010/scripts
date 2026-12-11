
# ==========================================
# SYSTEM HEALTH CHECKUP
# Version 1.0
# Created by Julbab0010
# ==========================================

Write-Host "=== SYSTEM INFO ==="
Get-ComputerInfo | Select-Object CsName, WindowsVersion, OsArchitecture

Write-Host "`n=== DISK SPACE ==="
Get-PSDrive C

Write-Host "`n=== MEMORY ==="
Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory

Write-Host "`n=== TOP PROCESSES ==="
Get-Process | Sort-Object CPU -Descending | Select-Object -First 5

Write-Host "`n=== STARTUP PROGRAMS ==="
Get-CimInstance Win32_StartupCommand | Select Name, Command

Read-Host "Press Enter to close this window"


exit 0