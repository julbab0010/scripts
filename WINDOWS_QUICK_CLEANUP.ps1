
# ==========================================
# WINDOWS QUICK CLEANUP
# Version 2.0
# Created by Julien Babineau
# ==========================================

$LogDirectory = Join-Path $env:ProgramData "WindowsQuickCleanup"
$LogFile = Join-Path $LogDirectory "cleanup.log"

New-Item -ItemType Directory -Path $LogDirectory -Force |
    Out-Null

$script:Failures = 0
$script:Skipped = 0
$script:Removed = 0

function Write-Log {
    param([string]$Message)

    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Entry = "[$Timestamp] $Message"

    Add-Content -Path $LogFile -Value $Entry
    Write-Host $Entry
}

# Remove folder contents individually
function Clear-FolderContents {
    param([string]$Path)

    $Items = Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop

    foreach ($Item in $Items) {

        try {
            if ($Item.PSIsContainer -and
                -not ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {

                Clear-FolderContents -Path $Item.FullName

                # Remove directory after processing its contents
                Remove-Item -LiteralPath $Item.FullName `
                    -Force -ErrorAction Stop
            }
            else {
                Remove-Item -LiteralPath $Item.FullName `
                    -Force -Recurse -ErrorAction Stop
            }

            $script:Removed++
        }
        catch {
            $script:Skipped++
            Write-Log "SKIPPED: $($Item.FullName) - $($_.Exception.Message)"
        }
    }
}

function Invoke-CleanupStep {
    param(
        [string]$Name,
        [scriptblock]$Action
    )

    Write-Log "STARTING: $Name"

    try {
        & $Action
        Write-Log "COMPLETED: $Name"
    }
    catch {
        $script:Failures++
        Write-Log "FAILED: $Name - $($_.Exception.Message)"
    }
}

# Record initial disk space
$SpaceBefore = (Get-CimInstance Win32_LogicalDisk `
    -Filter "DeviceID='C:'").FreeSpace

Write-Log "================================"
Write-Log "Starting Windows Quick Cleanup"
Write-Log "================================"

Write-Log ("Free space before: {0:N2} GB" -f ($SpaceBefore / 1GB))

# 1. User temporary files
Invoke-CleanupStep "User temporary files" {
    Clear-FolderContents -Path $env:TEMP
}

# 2. Windows temporary files
Invoke-CleanupStep "Windows temporary files" {
    Clear-FolderContents -Path "C:\Windows\Temp"
}

# 3. Recycle Bin
Invoke-CleanupStep "Recycle Bin" {
    Clear-RecycleBin -Force -ErrorAction Stop
}

# 4. Windows Update cache
$Services = @("DoSvc", "BITS", "wuauserv")
$OriginallyRunning = @()

try {
    Write-Log "Stopping Windows Update related services..."

    foreach ($Service in $Services) {
        $State = Get-Service -Name $Service -ErrorAction Stop

        if ($State.Status -eq "Running") {
            $OriginallyRunning += $Service

            try {
                Stop-Service -Name $Service -Force -ErrorAction Stop
                (Get-Service -Name $Service).WaitForStatus(
                    "Stopped",
                    [TimeSpan]::FromSeconds(30)
                )

                Write-Log "STOPPED: $Service"
            }
            catch {
                $script:Failures++
                Write-Log "SERVICE STOP FAILED: $Service - $($_.Exception.Message)"
            }
        }
    }

    # Attempt cache cleanup even if a service failed to stop
    Invoke-CleanupStep "Windows Update download cache" {
        Clear-FolderContents -Path "C:\Windows\SoftwareDistribution\Download"
    }
}
finally {
    # Restore services that were running before cleanup
    foreach ($Service in $OriginallyRunning) {
        try {
            Start-Service -Name $Service -ErrorAction Stop
            Write-Log "RESTARTED: $Service"
        }
        catch {
            $script:Failures++
            Write-Log "SERVICE RESTART FAILED: $Service - $($_.Exception.Message)"
        }
    }
}

# 5. Disk space report
$SpaceAfter = (Get-CimInstance Win32_LogicalDisk `
    -Filter "DeviceID='C:'").FreeSpace

$SpaceRecovered = $SpaceAfter - $SpaceBefore

Write-Log "================================"
Write-Log "CLEANUP SUMMARY"
Write-Log "================================"

Write-Log ("Free space before: {0:N2} GB" -f ($SpaceBefore / 1GB))
Write-Log ("Free space after:  {0:N2} GB" -f ($SpaceAfter / 1GB))
Write-Log ("Space recovered:   {0:N2} MB" -f ($SpaceRecovered / 1MB))
Write-Log "Items removed: $script:Removed"
Write-Log "Items skipped: $script:Skipped"
Write-Log "Operation failures: $script:Failures"

if ($script:Failures -eq 0) {
    Write-Log "CLEANUP COMPLETED"
    Write-Log "Exit Code: 0"
}
else {
    Write-Log "CLEANUP COMPLETED WITH ERRORS"
    Write-Log "Exit Code: 1"
}

Write-Log "================================"

Write-Host ""
Write-Host "Disk space recovered: $([math]::Round($SpaceRecovered / 1MB, 2)) MB" -ForegroundColor Green
Write-Host "Items removed: $script:Removed"
Write-Host "Items skipped: $script:Skipped"
Write-Host "Log: $LogFile"

Read-Host "Press Enter to exit"

if ($script:Failures -gt 0) {
    exit 1
}

exit 0
