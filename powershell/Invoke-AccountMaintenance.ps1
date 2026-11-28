<#
.SYNOPSIS
    Unlocks, resets, enables, or disables accounts listed in a CSV.
.DESCRIPTION
    Reads SamAccountName and Action from a CSV. Action is Unlock,
    ResetPassword, Enable, or Disable. The default run only writes a plan
    and a log. -Execute calls the Active Directory cmdlets on a host with RSAT.

    A password reset generates a random one-time secret, requires a change at
    next logon, and writes it to -SecretPath. The log does not contain it.

    This is a personal lab script. It was not deployed at an employer.
.PARAMETER CsvPath
    CSV with columns SamAccountName and Action.
.PARAMETER Execute
    Apply the actions in Active Directory. Omit it for a dry run.
.PARAMETER LogPath
    Log file. Parent folders are created when the script runs.
.PARAMETER ResultPath
    Review CSV written after validation succeeds.
.PARAMETER SecretPath
    CSV created only when -Execute successfully resets a sign-in secret.
.EXAMPLE
    ./powershell/Invoke-AccountMaintenance.ps1 -CsvPath ./samples/account-actions.csv

    Dry-run the sample unlock, reset, enable, and disable rows.
.EXAMPLE
    ./powershell/Invoke-AccountMaintenance.ps1 -CsvPath ./samples/account-actions.csv -Execute -WhatIf

    Shows the directory action without applying it.
.EXAMPLE
    ./powershell/Invoke-AccountMaintenance.ps1 -CsvPath ./samples/account-actions.csv -Execute

    Applies the CSV on a management host that has the ActiveDirectory module.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
    Accounts in the sample file are fictional.
#>
#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$CsvPath,

    [Parameter()]
    [switch]$Execute,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/account-maintenance.log'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$ResultPath = $(Join-Path $PSScriptRoot '../output/account-maintenance.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$SecretPath = $(Join-Path $PSScriptRoot '../output/account-passwords.csv')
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
        $apply = [bool]$PSCmdlet.ShouldProcess($CsvPath, 'Apply account maintenance from the CSV')
    }

    $results = HelpdeskTools\Invoke-AccountMaintenance -CsvPath $CsvPath -LogPath $LogPath -SecretPath $SecretPath -Execute:$apply
    HelpdeskTools\Write-HelpdeskCsv -Row $results -Path $ResultPath
    $failed = @($results | Where-Object { $_.Mode -eq 'Failed' }).Count
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Account maintenance results written to $ResultPath. Rows=$($results.Count) Failed=$failed."
    Write-Output "Wrote $($results.Count) rows to $ResultPath"
    if ($failed -gt 0) {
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
