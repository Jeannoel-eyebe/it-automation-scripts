<#
.SYNOPSIS
    Plans Active Directory users from a CSV, and creates them only with -Execute.
.DESCRIPTION
    Reads a new-user CSV, checks every row, and writes a review plan.
    Without -Execute the script does not contact Active Directory and does not
    create passwords. With -Execute, on a host that has the ActiveDirectory
    module, it creates each user, optionally sets a manager and groups, and
    writes temporary passwords to a separate file. Passwords are not written
    to the log. Change at next logon is always required.

    This is a personal lab script. It was not deployed at an employer.
    Use a fictional lab domain such as corp.example.local.
.PARAMETER CsvPath
    CSV with FirstName, LastName, Department, Title, and OU.
    Optional columns: SamAccountName, ManagerSam, Groups, Enabled, Email.
.PARAMETER Execute
    Apply the plan in Active Directory. Omit it for a dry run.
.PARAMETER UpnSuffix
    DNS suffix for the user principal name. Default: corp.example.local.
.PARAMETER LogPath
    Log file. Parent folders are created when the script runs.
.PARAMETER PlanPath
    Review CSV written on every successful validation.
.PARAMETER SecretPath
    CSV created only when -Execute issues a one-time sign-in secret.
    Deliver that file through an approved channel, then delete it.
.EXAMPLE
    ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv

    Validates the sample file and writes a dry-run plan. No directory changes.
.EXAMPLE
    ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv -Execute -WhatIf

    Shows the Active Directory action that -Execute would run, and still does not apply it.
.EXAMPLE
    ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv -Execute

    Creates the users on a management host that has RSAT and rights in the target OU.
    A partial failure can leave an account that was created before a later step failed.
    Read the plan's Error column before running the file again.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
    Sample people and corp.example.local are fictional.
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
    [string]$UpnSuffix = 'corp.example.local',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/new-user-onboarding.log'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$PlanPath = $(Join-Path $PSScriptRoot '../output/onboarding-plan.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$SecretPath = $(Join-Path $PSScriptRoot '../output/onboarding-passwords.csv')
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
        $apply = [bool]$PSCmdlet.ShouldProcess($CsvPath, 'Create directory users from the CSV')
    }

    $plan = HelpdeskTools\Invoke-UserOnboarding -CsvPath $CsvPath -UpnSuffix $UpnSuffix -LogPath $LogPath -SecretPath $SecretPath -Execute:$apply
    HelpdeskTools\Write-HelpdeskCsv -Row $plan -Path $PlanPath
    $failed = @($plan | Where-Object { $_.Mode -eq 'Failed' }).Count
    $created = @($plan | Where-Object { $_.Mode -eq 'Created' }).Count
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Onboarding plan written to $PlanPath. Rows=$($plan.Count) Created=$created Failed=$failed."
    Write-Output "Wrote $($plan.Count) rows to $PlanPath"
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
