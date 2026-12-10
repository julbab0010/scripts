
# ==========================================
# WINDOWS QUICK CLEANUP
# Version 3.2
# Created by Julbab0010
# ==========================================

# ------------------------------------------
# CONFIGURATION
# ------------------------------------------

$LogDirectory = Join-Path $env:ProgramData "WindowsQuickCleanup"
$LogFile = Join-Path $LogDirectory "cleanup.log"

$MaxLogSizeMB = 5
$MaxArchivedLogs = 5

# Disable standard PowerShell confirmation prompts
$ConfirmPreference = 'None'

# ------------------------------------------
# INITIALIZATION
# ------------------------------------------

New-Item -ItemType Directory -Path $LogDirectory -Force |
    Out-Null

$script:Failures = 0
$script:FilesRemoved = 0
$script:DirectoriesRemoved = 0
$script:FilesSkipped = 0
$script:DirectoriesSkipped = 0
$script:ActiveCategory = $null
$script:CategoryStats = @()

$StartTime = Get-Date
$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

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
                -Destination $ArchivePath `
                -Confirm:$false -ErrorAction Stop
        }
        catch {
            Write-Warning "Log rotation failed: $($_.Exception.Message)"
        }
    }
}

# Keep only the five most recent archived logs
Get-ChildItem -Path $LogDirectory `
    -Filter "cleanup-*.log" -File `
    -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -Skip $MaxArchivedLogs |
    ForEach-Object {
        Remove-Item -LiteralPath $_.FullName `
            -Force -Confirm:$false `
            -ErrorAction SilentlyContinue
    }

# ------------------------------------------
# DISK SPACE
# ------------------------------------------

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
# STATISTICS
# ------------------------------------------

function Add-Skipped {
    param(
        [string]$Message,
        [bool]$IsDirectory = $false
    )

    if ($IsDirectory) {
        $script:DirectoriesSkipped++

        if ($script:ActiveCategory) {
            $script:ActiveCategory.DirectoriesSkipped++
        }
    }
    else {
        $script:FilesSkipped++

        if ($script:ActiveCategory) {
            $script:ActiveCategory.FilesSkipped++
        }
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

# ------------------------------------------
# SAFE FOLDER CLEANUP
# ------------------------------------------

function Clear-FolderContents {
    param(
        [string]$Path,
        [string[]]$ExcludeDirectoryNames = @()
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Log "Folder not found: $Path"
        return
    }

    $Items = Get-ChildItem -LiteralPath $Path -Force `
        -ErrorAction Stop

    foreach ($Item in $Items) {

        $IsDirectory = $Item.PSIsContainer

        try {

            if ($IsDirectory -and
                -not ($Item.Attributes -band
                    [IO.FileAttributes]::ReparsePoint)) {

                # Preserve explicitly excluded directories and their contents.
                if ($ExcludeDirectoryNames -contains $Item.Name) {
                    Add-Skipped `
                        -Message "$($Item.FullName) - Excluded by cleanup policy" `
                        -IsDirectory $true
                    continue
                }

                # Recursively process regular directories.
                Clear-FolderContents -Path $Item.FullName `
                    -ExcludeDirectoryNames $ExcludeDirectoryNames

                # Only remove a directory if it is now empty.
                # .NET Directory.Delete(..., $false) never prompts and
                # will not recursively delete anything left behind.
                $RemainingItems = @(Get-ChildItem -LiteralPath $Item.FullName `
                    -Force -ErrorAction Stop)

                if ($RemainingItems.Count -gt 0) {
                    Add-Skipped `
                        -Message "$($Item.FullName) - Preserved because it still contains items" `
                        -IsDirectory $true
                    continue
                }

                [System.IO.Directory]::Delete($Item.FullName, $false)
            }
            else {

                # Treat files and reparse points as individual items.
                Remove-Item -LiteralPath $Item.FullName `
                    -Force -Confirm:$false -ErrorAction Stop
            }

            if ($IsDirectory) {

                $script:DirectoriesRemoved++

                if ($script:ActiveCategory) {
                    $script:ActiveCategory.DirectoriesRemoved++
                }
            }
            else {

                $script:FilesRemoved++

                if ($script:ActiveCategory) {
                    $script:ActiveCategory.FilesRemoved++
                }
            }
        }
        catch {
            Add-Skipped `
                -Message "$($Item.FullName) - $($_.Exception.Message)" `
                -IsDirectory $IsDirectory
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
        FilesRemoved = 0
        DirectoriesRemoved = 0
        FilesSkipped = 0
        DirectoriesSkipped = 0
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

        Write-Log "Duration: $($Category.Duration)"
        Write-Log "Files removed: $($Category.FilesRemoved)"
        Write-Log "Directories removed: $($Category.DirectoriesRemoved)"
        Write-Log "Files skipped: $($Category.FilesSkipped)"
        Write-Log "Directories skipped: $($Category.DirectoriesSkipped)"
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
    $OS = Get-CimInstance Win32_OperatingSystem `
        -ErrorAction Stop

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
Write-Log "WINDOWS QUICK CLEANUP v3.2"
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

    Clear-RecycleBin -Force -Confirm:$false `
        -ErrorAction Stop

    Write-Log "Recycle Bin cleanup command completed."
    Write-Log "Individual Recycle Bin item counts are not available."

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

        Clear-FolderContents -Path `
            "C:\Windows\SoftwareDistribution\Download" `
            -ExcludeDirectoryNames @("Metadata")

    }
    finally {

        # Restore services that were originally running
        foreach ($Service in $OriginallyRunning) {

            try {
                $CurrentState = Get-Service -Name $Service `
                    -ErrorAction Stop

                if ($CurrentState.Status -ne "Running") {

                    Start-Service -Name $Service `
                        -ErrorAction Stop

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
    Write-Log "Files removed: $($Category.FilesRemoved)"
    Write-Log "Directories removed: $($Category.DirectoriesRemoved)"
    Write-Log "Files skipped: $($Category.FilesSkipped)"
    Write-Log "Directories skipped: $($Category.DirectoriesSkipped)"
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
Write-Log "Files removed: $script:FilesRemoved"
Write-Log "Directories removed: $script:DirectoriesRemoved"
Write-Log "Files skipped: $script:FilesSkipped"
Write-Log "Directories skipped: $script:DirectoriesSkipped"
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
Write-Host "Files removed: $script:FilesRemoved"
Write-Host "Directories removed: $script:DirectoriesRemoved"
Write-Host "Files skipped: $script:FilesSkipped"
Write-Host "Directories skipped: $script:DirectoriesSkipped"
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
