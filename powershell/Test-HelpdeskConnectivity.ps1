<#
.SYNOPSIS
    Checks DNS, ping, and a few TCP ports for hosts you name.
.DESCRIPTION
    For each host, resolves DNS, sends one ICMP echo, and tries the TCP ports
    you list. The result CSV includes a short diagnosis a technician can paste
    into a ticket. This is read-only. It allows at most 100 hosts and 10 ports
    so it stays a connectivity check and not a scanner.

    This is a personal lab script. Sample names use corp.example.local.
.PARAMETER ComputerName
    One or more hosts or IP addresses. Do not combine with -HostsFile.
.PARAMETER HostsFile
    Text file with one host per line. Blank lines and # comments are ignored.
.PARAMETER Port
    TCP ports to try. Default: 443, 445, 3389. Maximum of 10 ports.
.PARAMETER TimeoutSeconds
    Per-check timeout from 1 to 15 seconds. Default: 2.
.PARAMETER OutputPath
    CSV file for the results.
.PARAMETER LogPath
    Log file for each host and its diagnosis.
.EXAMPLE
    ./powershell/Test-HelpdeskConnectivity.ps1 -ComputerName 127.0.0.1 -Port 443

    Checks DNS, ping, and TCP 443 on the local host.
.EXAMPLE
    ./powershell/Test-HelpdeskConnectivity.ps1 -HostsFile ./samples/hosts.txt -Port 443,445

    Checks every uncommented host in the sample file.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
#>
#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName = 'Name')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Name')]
    [ValidateCount(1, 100)]
    [string[]]$ComputerName,

    [Parameter(Mandatory, ParameterSetName = 'File')]
    [ValidateNotNullOrEmpty()]
    [string]$HostsFile,

    [Parameter()]
    [ValidateCount(1, 10)]
    [ValidateRange(1, 65535)]
    [int[]]$Port = @(443, 445, 3389),

    [Parameter()]
    [ValidateRange(1, 15)]
    [int]$TimeoutSeconds = 2,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$OutputPath = $(Join-Path $PSScriptRoot '../output/connectivity.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/connectivity.log')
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
    if ($PSCmdlet.ParameterSetName -eq 'File') {
        $ComputerName = HelpdeskTools\Get-HelpdeskHostList -Path $HostsFile
    }

    $results = HelpdeskTools\Test-HelpdeskConnectivity -ComputerName $ComputerName -Port $Port -TimeoutSeconds $TimeoutSeconds -LogPath $LogPath
    HelpdeskTools\Write-HelpdeskCsv -Row $results -Path $OutputPath
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Connectivity results written to $OutputPath. Hosts=$($results.Count)."
    Write-Output "Wrote $($results.Count) rows to $OutputPath"
    exit 0
}
catch {
    if (Get-Command -Name Write-HelpdeskLog -ErrorAction SilentlyContinue) {
        HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message $_.Exception.Message
    }

    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
