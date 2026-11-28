<#
.SYNOPSIS
    Collects recent log files into a zip named for a ticket.
.DESCRIPTION
    Searches the folders or files you name for log, txt, csv, evtx, and xml
    files. It keeps the newest matches, up to -MaxFiles, and skips files
    larger than -MaxFileSizeMB. The default is a dry run that lists the files
    and copies nothing. -Execute copies them into a new folder, writes
    manifest.csv, and creates a zip. Source files are copied, not moved.
    Symbolic links are skipped.

    Ticket numbers use a ServiceNow-style form such as INC0012345 because that
    is a common helpdesk format. This script was not used at an employer.
.PARAMETER TicketNumber
    Ticket id. Must look like INC0012345, REQ0001234, RITM0001234, or CHG0001234.
.PARAMETER SourcePath
    One or more files or directories to search.
.PARAMETER OutputDirectory
    Parent folder for the ticket directory and zip. Default: output.
.PARAMETER Execute
    Copy files and create the zip. Omit it for a dry run.
.PARAMETER MaxFiles
    Newest matching files to keep, from 1 to 500. Default: 50.
.PARAMETER MaxFileSizeMB
    Skip a file larger than this many megabytes. Default: 25.
.PARAMETER LogPath
    Log file.
.EXAMPLE
    ./powershell/Export-TicketLog.ps1 -TicketNumber INC0012345 -SourcePath ./samples

    Lists which sample files would be collected. The sample folder has no logs,
    so the result can be empty. Point -SourcePath at a temp folder of .log files
    when you are practicing.
.EXAMPLE
    ./powershell/Export-TicketLog.ps1 -TicketNumber INC0012345 -SourcePath C:\Temp\case -Execute

    Copies the newest matching logs and writes a zip under output.
.NOTES
    Author: Jean Noel Eyebe. Personal portfolio / lab project. MIT License.
    Windows event logs are not read directly. Export them to .evtx or .csv first,
    or copy the files the ticket already names.
#>
#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^(INC|REQ|RITM|CHG)\d{6,10}$')]
    [string]$TicketNumber,

    [Parameter(Mandatory)]
    [ValidateCount(1, 20)]
    [string[]]$SourcePath,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$OutputDirectory = $(Join-Path $PSScriptRoot '../output'),

    [Parameter()]
    [switch]$Execute,

    [Parameter()]
    [ValidateRange(1, 500)]
    [int]$MaxFiles = 50,

    [Parameter()]
    [ValidateRange(1, 200)]
    [int]$MaxFileSizeMB = 25,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $(Join-Path $PSScriptRoot '../logs/ticket-logs.log')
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
        $apply = [bool]$PSCmdlet.ShouldProcess($TicketNumber, 'Copy logs into a ticket archive')
    }

    $manifest = HelpdeskTools\Export-TicketLog -TicketNumber $TicketNumber -SourcePath $SourcePath -OutputDirectory $OutputDirectory -MaxFiles $MaxFiles -MaxFileSizeMB $MaxFileSizeMB -LogPath $LogPath -Execute:$apply
    $count = $manifest.Count
    HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Message "Ticket $TicketNumber matched $count file(s)."
    Write-Output "Ticket $TicketNumber matched $count file(s)."
    exit 0
}
catch {
    if (Get-Command -Name Write-HelpdeskLog -ErrorAction SilentlyContinue) {
        HelpdeskTools\Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message $_.Exception.Message
    }

    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
