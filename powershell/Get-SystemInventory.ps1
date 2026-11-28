<#
.SYNOPSIS
    Writes a one-row CSV inventory of this computer.
.DESCRIPTION
    Collects the computer name, operating system, architecture, processor count,
    memory, filesystem free space, and non-loopback IPv4 addresses. The script
    only reads local data. On Windows it uses CIM when that is available. On
    Linux it reads /etc/os-release and /proc/meminfo.

    This is a personal lab script for a helpdesk inventory attachment.
.PARAMETER OutputPath
    CSV file to create. Parent folders are created when needed.
.PARAMETER LogPath
    Log file for the collection timestamp and output path.
.EXAMPLE
    ./powershell/Get-SystemInventory.ps1

    Writes output/system-inventory.csv next to the repository.
.EXAMPLE
    ./powershell/Get-SystemInventory.ps1 -OutputPath ./output/pc-1042.csv

    Writes the inventory to a path you choose, for example one file per ticket.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
#>
#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = $(Join-Path $PSScriptRoot '../output/system-inventory.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/system-inventory.log')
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
    $inventory = HelpdeskTools\Get-SystemInventory
    HelpdeskTools\Write-HelpdeskCsv -Row $inventory -Path $OutputPath
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Inventory for $($inventory.ComputerName) written to $OutputPath."
    Write-Output "Wrote inventory for $($inventory.ComputerName) to $OutputPath"
    exit 0
}
catch {
    if (Get-Command -Name Write-HelpdeskLog -ErrorAction SilentlyContinue) {
        HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message $_.Exception.Message
    }

    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
