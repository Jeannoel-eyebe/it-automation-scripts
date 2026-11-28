<#
.SYNOPSIS
    Reports or deletes aged files in a folder you name.
.DESCRIPTION
    Finds files last written more than -OlderThanDays ago. The default is a
    dry run that logs each path and deletes nothing. -Execute deletes those
    files. The script refuses a drive root, your home directory, and protected
    system directories such as /etc, /usr, and C:\Windows. It does not follow
    symbolic links. Empty directories are left in place.

    This is a personal lab script. Point it at a temp folder, not a profile.
.PARAMETER Path
    Directory to scan. Defaults to the current user temp folder.
.PARAMETER OlderThanDays
    Age cutoff in days, from 1 to 3650. Default: 7.
.PARAMETER Execute
    Delete the matching files. Omit it for a dry run.
.PARAMETER LogPath
    Log file. Parent folders are created when the script runs.
.EXAMPLE
    ./powershell/Clear-TempFile.ps1 -Path $env:TEMP

    Lists temp files older than 7 days and does not delete them.
.EXAMPLE
    ./powershell/Clear-TempFile.ps1 -Path C:\Temp\ticket-scratch -OlderThanDays 14 -Execute

    Deletes files in that scratch folder that were last written more than 14 days ago.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
#>
#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$Path = $(if ([string]::IsNullOrWhiteSpace($env:TEMP)) { '/tmp' } else { $env:TEMP }),

    [Parameter()]
    [ValidateRange(1, 3650)]
    [int]$OlderThanDays = 7,

    [Parameter()]
    [switch]$Execute,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/temp-file-cleanup.log')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

$manifestPath = Join-Path $PSScriptRoot 'HelpdeskTools.psd1'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Write-Error -Message 'HelpdeskTools.psd1 was not found beside this script. Keep the powershell folder together.' -ErrorAction Continue
    exit 1
}

Import-Module -Name $manifestPath -Force

try {
    $apply = $false
    if ($Execute) {
        $apply = [bool]$PSCmdlet.ShouldProcess($Path, "Delete files older than $OlderThanDays days")
    }

    $summary = HelpdeskTools\Clear-TempFile -Path $Path -OlderThanDays $OlderThanDays -LogPath $LogPath -Execute:$apply
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Cleanup $($summary.Mode). Candidates=$($summary.CandidateCount) Removed=$($summary.RemovedCount) Failed=$($summary.FailedCount)."
    Write-Output "$($summary.Mode): $($summary.CandidateCount) files, $($summary.CandidateBytes) bytes, removed $($summary.RemovedCount), failed $($summary.FailedCount)."
    if ($summary.FailedCount -gt 0) {
        exit 2
    }

    exit 0
}
catch {
    if (Get-Command -Name Write-HelpdeskLog -ErrorAction SilentlyContinue) {
        HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message $_.Exception.Message
    }

    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
