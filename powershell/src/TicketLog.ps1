# Copies a bounded set of recent log files into a folder named for a ticket
# and zips that folder. The default is a dry run that only lists matches.
# Event-log export is intentionally opt-in and Windows-only; pass files the
# ticket already needs, or collect them on the affected PC first.

function Export-TicketLog {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^(INC|REQ|RITM|CHG)\d{6,10}$')]
        [string]$TicketNumber,

        [Parameter(Mandatory)]
        [ValidateCount(1, 20)]
        [string[]]$SourcePath,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$OutputDirectory,

        [Parameter()]
        [ValidateRange(1, 500)]
        [int]$MaxFiles = 50,

        [Parameter()]
        [ValidateRange(1, 200)]
        [int]$MaxFileSizeMB = 25,

        [Parameter()]
        [switch]$Execute,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    $allowedExtensions = @('.log', '.txt', '.csv', '.evtx', '.xml')
    $maxBytes = [int64]$MaxFileSizeMB * 1MB
    $candidates = [System.Collections.Generic.List[object]]::new()

    foreach ($source in $SourcePath) {
        if (-not (Test-Path -LiteralPath $source)) {
            throw "Source path not found: $source"
        }

        $item = Get-Item -LiteralPath $source -Force
        if ($item.LinkType) {
            throw "Refusing to follow a symbolic link or junction: $source"
        }

        $files = @($item)
        if ($item.PSIsContainer) {
            $files = @(Get-ChildItem -LiteralPath $item.FullName -File -Recurse -Force -ErrorAction SilentlyContinue)
        }

        foreach ($file in $files) {
            if ($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                Write-HelpdeskLog -LogPath $LogPath -Level WARN -Message "Skipping symbolic link $($file.FullName)."
                continue
            }

            $extension = $file.Extension.ToLowerInvariant()
            if ($allowedExtensions -notcontains $extension) {
                continue
            }

            if ($file.Length -gt $maxBytes) {
                Write-HelpdeskLog -LogPath $LogPath -Level WARN -Message "Skipping $($file.FullName) because it is larger than $MaxFileSizeMB MB."
                continue
            }

            $candidates.Add($file)
        }
    }

    $selected = @(
        $candidates |
            Sort-Object -Property LastWriteTime -Descending |
            Select-Object -First $MaxFiles
    )
    $apply = $false
    if ($Execute) {
        $apply = [bool]$PSCmdlet.ShouldProcess($TicketNumber, 'Copy logs into a ticket archive')
    }

    $mode = 'DryRun'
    if ($apply) {
        $mode = 'Copied'
    }

    $archive = ''
    $destination = $null
    if ($apply -and $selected.Count -eq 0) {
        Write-HelpdeskLog -LogPath $LogPath -Level WARN -Message "No matching log files for $TicketNumber."
        return , @()
    }

    if ($apply) {
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
        $destination = Join-Path $OutputDirectory "$TicketNumber-$stamp"
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        $archive = "$destination.zip"
    }

    $usedNames = @{}
    $manifestRows = [System.Collections.Generic.List[object]]::new()
    foreach ($file in $selected) {
        $leaf = $file.Name
        if ($apply) {
            $suffix = 1
            while ($usedNames.ContainsKey($leaf)) {
                $suffix++
                $leaf = '{0}_{1}{2}' -f $file.BaseName, $suffix, $file.Extension
            }
            $usedNames[$leaf] = $true
            Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $destination $leaf) -ErrorAction Stop
            Write-HelpdeskLog -LogPath $LogPath -Message "Copied $($file.FullName) for $TicketNumber."
        }
        else {
            Write-HelpdeskLog -LogPath $LogPath -Message "DRY-RUN would collect $($file.FullName) for $TicketNumber."
        }

        $manifestRows.Add([pscustomobject]@{
                TicketNumber     = $TicketNumber
                Source           = $file.FullName
                Bytes            = $file.Length
                LastWriteTimeUtc = $file.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
                Mode             = $mode
                Archive          = $archive
            })
    }

    if ($apply) {
        $manifestPath = Join-Path $destination 'manifest.csv'
        Write-HelpdeskCsv -Row $manifestRows.ToArray() -Path $manifestPath
        Compress-Archive -Path (Join-Path $destination '*') -DestinationPath $archive -Force
        Write-HelpdeskLog -LogPath $LogPath -Message "Collected $($selected.Count) files for $TicketNumber into $archive."
    }

    return , $manifestRows.ToArray()
}
