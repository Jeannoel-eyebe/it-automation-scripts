<#
.SYNOPSIS
    Flags stale, unused, or disabled accounts in a directory export.
.DESCRIPTION
    Reads an account export and classifies each row. An enabled account is
    reported when it never logged on and is older than -InactiveDays, when the
    last logon is at least that old, or when the password was never set or is
    at least that old. Disabled accounts are reported so they can be reviewed
    for deletion. The script does not change the directory.

    Dates may be yyyy-MM-dd, yyyy-MM-dd HH:mm:ss, or M/d/yyyy.
    This is a personal lab script. The sample export is fictional.
.PARAMETER CsvPath
    CSV with SamAccountName, Enabled, LastLogonDate, WhenCreated, and
    PasswordLastSet. Department is optional.
.PARAMETER InactiveDays
    Age threshold from 1 to 3650. Default: 90. The threshold day itself counts
    as stale.
.PARAMETER AsOf
    Report date. Default: today. Set this in tests and in examples so the
    result does not change every day.
.PARAMETER OutputPath
    CSV file for the findings. A header is still written when nobody is stale.
.PARAMETER LogPath
    Log file with the count of findings.
.EXAMPLE
    ./powershell/Get-StaleAccountReport.ps1 -CsvPath ./samples/ad-account-export.csv -AsOf 2026-11-28

    Builds the sample report as of 28 November 2026.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
    Review the recommended action with the user's manager before disabling anyone.
#>
#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$CsvPath,

    [Parameter()]
    [ValidateRange(1, 3650)]
    [int]$InactiveDays = 90,

    [Parameter()]
    [datetime]$AsOf = (Get-Date),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = $(Join-Path $PSScriptRoot '../output/stale-accounts.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/stale-accounts.log')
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
    $findings = HelpdeskTools\Get-StaleAccountReport -CsvPath $CsvPath -InactiveDays $InactiveDays -AsOf $AsOf -LogPath $LogPath
    if ($findings.Count -eq 0) {
        $directory = Split-Path -Parent $OutputPath
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }

        $header = 'SamAccountName,Enabled,Department,LastLogonDate,DaysSinceLogon,PasswordLastSet,DaysSincePasswordSet,Reason,RecommendedAction'
        Set-Content -LiteralPath $OutputPath -Value $header -Encoding utf8
    }
    else {
        HelpdeskTools\Write-HelpdeskCsv -Row $findings -Path $OutputPath
    }

    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Stale-account CSV written to $OutputPath."
    Write-Output "Wrote $($findings.Count) findings to $OutputPath"
    exit 0
}
catch {
    if (Get-Command -Name Write-HelpdeskLog -ErrorAction SilentlyContinue) {
        HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message $_.Exception.Message
    }

    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
