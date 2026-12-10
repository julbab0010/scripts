
# ==========================================
# WINDOWS QUICK CLEANUP
# Version 3.0
# Created by Julbab0010
# ==========================================

# ------------------------------------------
# CONFIGURATION
# ------------------------------------------

$LogDirectory = Join-Path $env:ProgramData "WindowsQuickCleanup"
$LogFile = Join-Path $LogDirectory "cleanup.log"

$MaxLogSizeMB = 5
$MaxArchivedLogs = 5

# ------------------------------------------
# INITIALIZATION
# ------------------------------------------

New-Item -ItemType Directory -Path $LogDirectory -Force |
    Out-Null

$script:Failures = 0
$script:Skipped = 0
$script:Removed = 0
$script:ActiveCategory = $null
$script:CategoryStats = @()

$StartTime = Get-Date
$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# ------------------------------------------
# LOG ROTATION
# ------------------------------------------

if (Test-Path $LogFile) {

    $LogSize = (Get-Item $LogFile).Length / 1MB

    if ($LogSize -ge $MaxLogSizeMB) {

        $ArchiveName = "cleanup-{0}.log" -f (
            Get-Date -Format "yyyyMMdd-HHmmss-fff"
        )

        $ArchivePath = Join-Path $LogDirectory $ArchiveName

        try {
            Move-Item -LiteralPath $LogFile `
                -Destination $ArchivePath -ErrorAction Stop
        }
        catch {
            Write-Warning "Log rotation failed: $($_.Exception.Message)"
        }
    }
}

# Keep only the five most recent archived logs
Get-ChildItem -Path $LogDirectory -Filter "cleanup-*.log" `
    -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $MaxArchivedLogs |
    Remove-Item -Force -Confirm:$false -ErrorAction SilentlyContinue

# ------------------------------------------
# LOGGING
# ------------------------------------------

function Write-Log {
    param([string]$Message)

    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Entry = "[$Timestamp] $Message"

    Add-Content -Path $LogFile -Value $Entry
    Write-Host $Entry
}

# ------------------------------------------
# STATISTICS HELPERS
# ------------------------------------------

function Add-Skipped {
    param([string]$Message)

    $script:Skipped++

    if ($script:ActiveCategory) {
        $script:ActiveCategory.Skipped++
    }

    Write-Log "SKIPPED: $Message"
}

function Add-Failure {
    param([string]$Message)

    $script:Failures++

    if ($script:ActiveCategory) {
        $script:ActiveCategory.Failures++
    }

    Write-Log "FAILED: $Message"
}

function Get-FreeSpace {

    try {
        $Disk = Get-CimInstance Win32_LogicalDisk `
            -Filter "DeviceID='C:'" -ErrorAction Stop

        if ($Disk) {
            return [long]$Disk.FreeSpace
        }
    }
    catch {
        Write-Log "WARNING: Unable to retrieve disk space."
    }

    return $null
}

# ------------------------------------------
# SAFE FOLDER CLEANUP
# ------------------------------------------

function Clear-FolderContents {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Log "Folder not found: $Path"
        return
    }

    $Items = Get-ChildItem -LiteralPath $Path -Force `
        -ErrorAction Stop

    foreach ($Item in $Items) {

        try {

            # Process regular directories recursively.
            # Do not traverse reparse points.
            if ($Item.PSIsContainer -and
                -not ($Item.Attributes -band
                    [IO.FileAttributes]::ReparsePoint)) {

                Clear-FolderContents -Path $Item.FullName

                Remove-Item -LiteralPath $Item.FullName `
                    -Force -Confirm:$false -ErrorAction Stop
            }
            else {

                Remove-Item -LiteralPath $Item.FullName `
                    -Force -Recurse -Confirm:$false `
                    -ErrorAction Stop
            }

            $script:Removed++

            if ($script:ActiveCategory) {
                $script:ActiveCategory.Removed++
            }
        }
        catch {
            Add-Skipped "$($Item.FullName) - $($_.Exception.Message)"
        }
    }
}

# ------------------------------------------
# CLEANUP OPERATION WRAPPER
# ------------------------------------------

function Invoke-CleanupStep {
    param(
        [string]$Name,
        [scriptblock]$Action
    )

    $Category = [PSCustomObject]@{
        Name = $Name
        Removed = 0
        Skipped = 0
        Failures = 0
        SpaceBefore = Get-FreeSpace
        SpaceAfter = $null
        SpaceRecovered = $null
        Duration = $null
    }

    $script:ActiveCategory = $Category

    $StepTimer = [System.Diagnostics.Stopwatch]::StartNew()

    Write-Log "================================"
    Write-Log "STARTING: $Name"

    try {
        & $Action
        Write-Log "COMPLETED: $Name"
    }
    catch {
        Add-Failure "$Name - $($_.Exception.Message)"
    }
    finally {

        $StepTimer.Stop()

        $Category.Duration = $StepTimer.Elapsed

        $Category.SpaceAfter = Get-FreeSpace

        if ($null -ne $Category.SpaceBefore -and
            $null -ne $Category.SpaceAfter) {

            $Category.SpaceRecovered =
                $Category.SpaceAfter - $Category.SpaceBefore
        }

        Write-Log ("Duration: {0}" -f $Category.Duration)
        Write-Log "Items removed: $($Category.Removed)"
        Write-Log "Items skipped: $($Category.Skipped)"
        Write-Log "Failures: $($Category.Failures)"

        if ($null -ne $Category.SpaceRecovered) {
            Write-Log ("Space recovered: {0:N2} MB" -f
                ($Category.SpaceRecovered / 1MB))
        }

        $script:CategoryStats += $Category
        $script:ActiveCategory = $null
    }
}

# ------------------------------------------
# SYSTEM INFORMATION
# ------------------------------------------

$ComputerName = $env:COMPUTERNAME

try {
    $OS = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop

    $WindowsVersion = $OS.Caption
    $WindowsBuild = $OS.BuildNumber
}
catch {
    $WindowsVersion = "Unknown"
    $WindowsBuild = "Unknown"
}

# ------------------------------------------
# START CLEANUP
# ------------------------------------------

$SpaceBefore = Get-FreeSpace

Write-Log "================================"
Write-Log "WINDOWS QUICK CLEANUP v3.0"
Write-Log "================================"

Write-Log "Computer: $ComputerName"
Write-Log "Windows: $WindowsVersion"
Write-Log "Build: $WindowsBuild"
Write-Log "Started: $StartTime"

if ($null -ne $SpaceBefore) {
    Write-Log ("Free space before: {0:N2} GB" -f
        ($SpaceBefore / 1GB))
}

# ------------------------------------------
# 1. USER TEMPORARY FILES
# ------------------------------------------

Invoke-CleanupStep "User temporary files" {

    Clear-FolderContents -Path $env:TEMP

}

# ------------------------------------------
# 2. WINDOWS TEMPORARY FILES
# ------------------------------------------

Invoke-CleanupStep "Windows temporary files" {

    Clear-FolderContents -Path "C:\Windows\Temp"

}

# ------------------------------------------
# 3. RECYCLE BIN
# ------------------------------------------

Invoke-CleanupStep "Recycle Bin" {

    Clear-RecycleBin -Force -ErrorAction Stop

}

# ------------------------------------------
# 4. WINDOWS UPDATE DOWNLOAD CACHE
# ------------------------------------------

Invoke-CleanupStep "Windows Update download cache" {

    $Services = @("DoSvc", "BITS", "wuauserv")
    $OriginallyRunning = @()

    try {

        Write-Log "Checking Windows Update services..."

        foreach ($Service in $Services) {

            try {
                $State = Get-Service -Name $Service `
                    -ErrorAction Stop

                if ($State.Status -eq "Running") {

                    $OriginallyRunning += $Service

                    try {
                        Stop-Service -Name $Service -Force `
                            -ErrorAction Stop

                        (Get-Service -Name $Service).WaitForStatus(
                            "Stopped",
                            [TimeSpan]::FromSeconds(30)
                        )

                        Write-Log "STOPPED: $Service"
                    }
                    catch {
                        Add-Failure "Could not stop $Service - $($_.Exception.Message)"
                    }
                }
                else {
                    Write-Log "NOT RUNNING: $Service"
                }
            }
            catch {
                Add-Failure "Could not check service $Service - $($_.Exception.Message)"
            }
        }

        # Attempt cache cleanup even if a service failed to stop.
        Clear-FolderContents -Path `
            "C:\Windows\SoftwareDistribution\Download"

    }
    finally {

        # Restore services that were originally running.
        foreach ($Service in $OriginallyRunning) {

            try {
                $CurrentState = Get-Service -Name $Service `
                    -ErrorAction Stop

                if ($CurrentState.Status -ne "Running") {

                    Start-Service -Name $Service -ErrorAction Stop

                    (Get-Service -Name $Service).WaitForStatus(
                        "Running",
                        [TimeSpan]::FromSeconds(30)
                    )
                }

                Write-Log "RESTORED: $Service"
            }
            catch {
                Add-Failure "Could not restart $Service - $($_.Exception.Message)"
            }
        }
    }
}

# ------------------------------------------
# FINAL DISK SPACE REPORT
# ------------------------------------------

$SpaceAfter = Get-FreeSpace
$Stopwatch.Stop()

$SpaceRecovered = $null

if ($null -ne $SpaceBefore -and
    $null -ne $SpaceAfter) {

    $SpaceRecovered = $SpaceAfter - $SpaceBefore
}

# ------------------------------------------
# FINAL SUMMARY
# ------------------------------------------

Write-Log "================================"
Write-Log "CLEANUP SUMMARY"
Write-Log "================================"

Write-Log "Computer: $ComputerName"
Write-Log "Windows: $WindowsVersion"
Write-Log "Build: $WindowsBuild"

Write-Log ""
Write-Log "PER-CATEGORY RESULTS"

foreach ($Category in $script:CategoryStats) {

    Write-Log "--------------------------------"
    Write-Log "$($Category.Name)"
    Write-Log "Duration: $($Category.Duration)"
    Write-Log "Removed: $($Category.Removed)"
    Write-Log "Skipped: $($Category.Skipped)"
    Write-Log "Failures: $($Category.Failures)"

    if ($null -ne $Category.SpaceRecovered) {
        Write-Log ("Space recovered: {0:N2} MB" -f
            ($Category.SpaceRecovered / 1MB))
    }
}

Write-Log "================================"
Write-Log "OVERALL RESULTS"
Write-Log "================================"

if ($null -ne $SpaceBefore -and
    $null -ne $SpaceAfter) {

    Write-Log ("Free space before: {0:N2} GB" -f
        ($SpaceBefore / 1GB))

    Write-Log ("Free space after: {0:N2} GB" -f
        ($SpaceAfter / 1GB))

    Write-Log ("Total space recovered: {0:N2} MB" -f
        ($SpaceRecovered / 1MB))
}

Write-Log "Total duration: $($Stopwatch.Elapsed)"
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

# ------------------------------------------
# CONSOLE SUMMARY
# ------------------------------------------

Write-Host ""
Write-Host "========================================"
Write-Host " WINDOWS QUICK CLEANUP COMPLETED"
Write-Host "========================================"

Write-Host "Computer: $ComputerName"
Write-Host "Items removed: $script:Removed"
Write-Host "Items skipped: $script:Skipped"
Write-Host "Failures: $script:Failures"
Write-Host "Duration: $($Stopwatch.Elapsed)"

if ($null -ne $SpaceRecovered) {
    Write-Host ("Space recovered: {0:N2} MB" -f
        ($SpaceRecovered / 1MB)) -ForegroundColor Green
}

Write-Host ""
Write-Host "Log file: $LogFile"

Read-Host "Press Enter to exit"

if ($script:Failures -gt 0) {
    exit 1
}

exit 0
