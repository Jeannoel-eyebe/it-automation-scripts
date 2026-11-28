# Deletes aged files under a directory a technician names.
# The default is a report only. -Execute is required to delete anything.
# Drive roots, the home directory, and protected system directories are refused.

function Clear-TempFile {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter()]
        [ValidateRange(1, 3650)]
        [int]$OlderThanDays = 7,

        [Parameter()]
        [switch]$Execute,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    $resolved = Get-SafeCleanupPath -Path $Path
    $cutoff = (Get-Date).AddDays(-1 * $OlderThanDays)
    Write-HelpdeskLog -LogPath $LogPath -Message "Scanning $resolved for files last written before $($cutoff.ToString('yyyy-MM-dd HH:mm:ss'))."

    $files = @(
        Get-ChildItem -LiteralPath $resolved -File -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object {
                $_.LastWriteTime -lt $cutoff -and
                -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
            }
    )

    $bytes = [int64]0
    if ($files.Count -gt 0) {
        $measured = $files | Measure-Object -Property Length -Sum
        if ($null -ne $measured.Sum) {
            $bytes = [int64]$measured.Sum
        }
    }

    $apply = $false
    if ($Execute) {
        $apply = [bool]$PSCmdlet.ShouldProcess(
            $resolved,
            "Delete files older than $OlderThanDays days"
        )
    }

    $removed = 0
    $failed = 0
    foreach ($file in $files) {
        if (-not $apply) {
            Write-HelpdeskLog -LogPath $LogPath -Message "DRY-RUN would delete $($file.FullName)"
            continue
        }

        if (-not $PSCmdlet.ShouldProcess($file.FullName, 'Delete file')) {
            continue
        }

        try {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            $removed++
            Write-HelpdeskLog -LogPath $LogPath -Message "Deleted $($file.FullName)"
        }
        catch {
            $failed++
            Write-HelpdeskLog -LogPath $LogPath -Level WARN -Message "Could not delete $($file.FullName): $($_.Exception.Message)"
        }
    }

    $mode = 'DryRun'
    if ($apply) {
        $mode = 'Executed'
    }

    return [pscustomobject]@{
        Path            = $resolved
        Mode            = $mode
        OlderThanDays   = $OlderThanDays
        CandidateCount  = $files.Count
        CandidateBytes  = $bytes
        RemovedCount    = $removed
        FailedCount     = $failed
    }
}
