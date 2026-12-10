# ==========================================
# WINDOWS QUICK CLEANUP
# Created by Julbab0010
# ==========================================

$LogDirectory = Join-Path $env:ProgramData "WindowsQuickCleanup"
$LogFile = Join-Path $LogDirectory "cleanup.log"

New-Item -ItemType Directory -Path $LogDirectory -Force | Out-Null

$script:Failures = 0

function Write-Log {
    param([string]$Message)

    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Entry = "[$Timestamp] $Message"

    Add-Content -Path $LogFile -Value $Entry
    Write-Host $Entry
}

function Invoke-CleanupStep {
    param(
        [string]$Name,
        [scriptblock]$Action
    )

    try {
        Write-Log "STARTING: $Name"
        & $Action
        Write-Log "SUCCESS: $Name"
    }
    catch {
        $script:Failures++
        Write-Log "FAILED: $Name - $($_.Exception.Message)"
    }
}

Write-Log "================================"
Write-Log "Starting Windows Quick Cleanup"
Write-Log "================================"

# 1. User temporary files
Invoke-CleanupStep "User temporary files" {
    Get-ChildItem -LiteralPath $env:TEMP -Force -ErrorAction Stop |
        Remove-Item -Recurse -Force -ErrorAction Stop
}

# 2. Windows temporary files
Invoke-CleanupStep "Windows temporary files" {
    Get-ChildItem -LiteralPath "C:\Windows\Temp" -Force -ErrorAction Stop |
        Remove-Item -Recurse -Force -ErrorAction Stop
}

# 3. Recycle Bin
Invoke-CleanupStep "Recycle Bin" {
    Clear-RecycleBin -Force -ErrorAction Stop
}

# 4. Windows Update cache
Invoke-CleanupStep "Stop Windows Update service" {
    Stop-Service wuauserv -Force -ErrorAction Stop
}

Invoke-CleanupStep "Windows Update download cache" {
    Get-ChildItem -LiteralPath "C:\Windows\SoftwareDistribution\Download" -Force -ErrorAction Stop |
        Remove-Item -Recurse -Force -ErrorAction Stop
}

Invoke-CleanupStep "Restart Windows Update service" {
    Start-Service wuauserv -ErrorAction Stop
}

# Summary
Write-Log "================================"

if ($script:Failures -eq 0) {
    Write-Log "CLEANUP COMPLETED SUCCESSFULLY"
    Write-Log "Exit Code: 0"
}
else {
    Write-Log "CLEANUP COMPLETED WITH ERRORS"
    Write-Log "Failed Operations: $script:Failures"
    Write-Log "Exit Code: 1"
}

Write-Log "================================"

Write-Host ""
Write-Host "Log saved to: $LogFile"

Read-Host "Press Enter to exit"

if ($script:Failures -gt 0) {
    exit 1
}

exit 0
