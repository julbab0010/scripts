
# ==========================================
# SYSTEM HEALTH CHECKUP
# Version 1.0
# Created by Julbab0010
# ==========================================

Write-Host "=== SYSTEM INFO ==="
# Query operating system details
$osInfo = Get-CimInstance -ClassName Win32_OperatingSystem |
    Select-Object CSName, Caption, Version, OSArchitecture

# Display formatted output in the console
Write-Host "=== Operating System Summary ===" -ForegroundColor Cyan
Write-Host "Computer Name : $($osInfo.CSName)"
Write-Host "OS Edition    : $($osInfo.Caption)"
Write-Host "Version       : $($osInfo.Version)"
Write-Host "Architecture  : $($osInfo.OSArchitecture)"

# Optional: Export the data to a CSV report
$osInfo | Export-Csv -Path ".\OS_Inventory.csv" -NoTypeInformation


#Get-ComputerInfo | Select-Object CsName, WindowsVersion, OsArchitecture

Write-Host "`n=== DISK SPACE ==="
$thresholdGB = 20
$drive = Get-PSDrive -Name C

$freeGB = [math]::Round($drive.Free / 1GB, 2)
$totalGB = [math]::Round(($drive.Used + $drive.Free) / 1GB, 2)
$freePercent = [math]::Round(($drive.Free / ($drive.Used + $drive.Free)) * 100, 1)

if ($freeGB -lt $thresholdGB) {
    Write-Warning "Low disk space on C:: $freeGB GB ($freePercent%) remaining of $totalGB GB."
    # Add alert or cleanup logic here (e.g., Send-MailMessage, webhook, or temp cleanup)
    exit 1
} else {
    Write-Output "OK: $freeGB GB ($freePercent%) free on C:."
    exit 0
}

#Get-PSDrive C

Write-Host "`n=== MEMORY ==="
# 1. Query the OS once and store the object
$osInfo = Get-CimInstance -ClassName Win32_OperatingSystem

# 2. Perform math and round values (WMI reports in KB, so divide by 1MB for GB)
$totalRamGB = [math]::Round($osInfo.TotalVisibleMemorySize / 1MB, 2)
$freeRamGB  = [math]::Round($osInfo.FreePhysicalMemory / 1MB, 2)
$usedRamGB  = [math]::Round($totalRamGB - $freeRamGB, 2)
$percentUsed = [math]::Round(($usedRamGB / $totalRamGB) * 100, 1)

# 3. Output or log the results
Write-Output "Memory Usage: $usedRamGB GB / $totalRamGB GB ($percentUsed%)"

# 4. Optional: Trigger an action based on a threshold
if ($percentUsed -ge 85) {
    Write-Warning "High memory usage detected! Only $freeRamGB GB remaining."
}

#Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory

Write-Host "`n=== TOP PROCESSES ==="
# Define log path
$logPath = "C:\Logs\TopCPU.log"

# Ensure the directory exists
$logDir = Split-Path -Path $logPath
if (-not (Test-Path -Path $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}

# Capture top 5 processes and round CPU seconds
$topProcesses = Get-Process | 
    Sort-Object CPU -Descending | 
    Select-Object -First 5 Name, Id, @{Name="CPU_Seconds"; Expression={[math]::Round($_.CPU, 2)}}

# Display in console
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
Write-Output "=== Top 5 CPU Processes at $timestamp ==="
$topProcesses | Format-Table -AutoSize

# Append to a text log
"=== $timestamp ===" | Out-File -FilePath $logPath -Append
$topProcesses | Out-File -FilePath $logPath -Append

#Get-Process | Sort-Object CPU -Descending | Select-Object -First 5

Write-Host "`n=== STARTUP PROGRAMS ==="
# 1. Query startup items and store them in an array
$StartupItems = @(Get-CimInstance -ClassName Win32_StartupCommand | Select-Object Name, Command, Location, User)

# 2. Check if any items were found
if ($StartupItems.Count -eq 0) {
    Write-Output "No startup commands found."
    exit
}

Write-Output "Found $($StartupItems.Count) startup item(s):`n"

# 3. Loop through each item to print full paths cleanly
foreach ($Item in $StartupItems) {
    Write-Output "Name     : $($Item.Name)"
    Write-Output "Command  : $($Item.Command)"
    Write-Output "User     : $($Item.User)"
    Write-Output "Location : $($Item.Location)"
    Write-Output ("-" * 40)
}

# 4. Optional: Export the results to a CSV file
$ExportPath = "$env:USERPROFILE\Desktop\StartupAudit_$(Get-Date -Format 'yyyyMMdd').csv"
$StartupItems | Export-Csv -Path $ExportPath -NoTypeInformation
Write-Output "Report saved to: $ExportPath"

#Get-CimInstance Win32_StartupCommand | Select Name, Command

Read-Host "Press Enter to close this window"


exit 0