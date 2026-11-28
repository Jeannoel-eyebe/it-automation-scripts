# Unlock, reset a password, enable, or disable accounts listed in a CSV.
# Nothing is sent to Active Directory unless -Execute is present.
# Temporary passwords are written to SecretPath and are never written to the log.

function Get-AccountAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Row,

        [Parameter(Mandatory)]
        [int]$RowNumber
    )

    $sam = (Get-HelpdeskRowValue -Row $Row -Name 'SamAccountName').ToLowerInvariant()
    $actionText = Get-HelpdeskRowValue -Row $Row -Name 'Action'
    if ([string]::IsNullOrWhiteSpace($sam) -and [string]::IsNullOrWhiteSpace($actionText)) {
        throw "Row ${RowNumber}: the row is blank."
    }

    if (-not (Test-HelpdeskSamAccountName -SamAccountName $sam)) {
        throw "Row ${RowNumber}: SamAccountName '$sam' must be 2-20 characters, start with a letter, and use only lowercase letters, digits, periods, or hyphens."
    }

    $canonical = @{
        'unlock'        = 'Unlock'
        'resetpassword' = 'ResetPassword'
        'enable'        = 'Enable'
        'disable'       = 'Disable'
    }
    $key = $actionText.ToLowerInvariant()
    if (-not $canonical.ContainsKey($key)) {
        throw "Row ${RowNumber}: Action '$actionText' must be Unlock, ResetPassword, Enable, or Disable."
    }

    return [pscustomobject]@{
        RowNumber      = $RowNumber
        SamAccountName = $sam
        Action         = $canonical[$key]
    }
}

function Invoke-AccountMaintenance {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$CsvPath,

        [Parameter()]
        [switch]$Execute,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SecretPath,

        [Parameter()]
        [scriptblock]$DirectoryCommand
    )

    $rows = @(Read-HelpdeskCsv -Path $CsvPath -RequiredColumn @('SamAccountName', 'Action'))
    $actions = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()
    $rowNumber = 1
    foreach ($row in $rows) {
        $rowNumber++
        try {
            $actions.Add((Get-AccountAction -Row $row -RowNumber $rowNumber))
        }
        catch {
            $problems.Add($_.Exception.Message)
        }
    }

    $seen = @{}
    foreach ($action in $actions) {
        $key = "$($action.SamAccountName)|$($action.Action)"
        if ($seen.ContainsKey($key)) {
            $problems.Add("Duplicate action $($action.Action) for '$($action.SamAccountName)' on rows $($seen[$key]) and $($action.RowNumber).")
        }
        else {
            $seen[$key] = $action.RowNumber
        }
    }

    if ($problems.Count -gt 0) {
        throw "Account CSV failed validation:`n$($problems -join [Environment]::NewLine)"
    }

    $apply = $false
    if ($Execute) {
        $apply = [bool]$PSCmdlet.ShouldProcess($CsvPath, 'Apply account maintenance from the CSV')
    }

    $useDefaultCommand = -not $PSBoundParameters.ContainsKey('DirectoryCommand')
    if ($apply -and $useDefaultCommand) {
        Import-ActiveDirectoryModule
        $DirectoryCommand = {
            param(
                $Action,
                $SamAccountName,
                [AllowNull()]
                [System.Security.SecureString]$SecurePassword
            )
            switch ($Action) {
                'Unlock' {
                    Unlock-ADAccount -Identity $SamAccountName
                }
                'Enable' {
                    Enable-ADAccount -Identity $SamAccountName
                }
                'Disable' {
                    Disable-ADAccount -Identity $SamAccountName
                }
                'ResetPassword' {
                    Set-ADAccountPassword -Identity $SamAccountName -Reset -NewPassword $SecurePassword
                    Set-ADUser -Identity $SamAccountName -ChangePasswordAtLogon $true
                }
                default {
                    throw "Unsupported action '$Action'."
                }
            }
        }
    }

    $issued = [System.Collections.Generic.List[object]]::new()
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($action in $actions) {
        $doAction = $apply -and $PSCmdlet.ShouldProcess(
            $action.SamAccountName,
            $action.Action
        )
        if (-not $doAction) {
            Write-HelpdeskLog -LogPath $LogPath -Message "DRY-RUN would $($action.Action) $($action.SamAccountName)."
            $results.Add([pscustomobject]@{
                    SamAccountName = $action.SamAccountName
                    Action         = $action.Action
                    Mode           = 'DryRun'
                    Error          = ''
                })
            continue
        }

        $plainPassword = $null
        $securePassword = $null
        if ($action.Action -eq 'ResetPassword') {
            $plainPassword = New-TemporaryPassword
            $securePassword = Get-TemporarySecurePassword -Password $plainPassword
        }

        try {
            & $DirectoryCommand $action.Action $action.SamAccountName $securePassword
            if ($action.Action -eq 'ResetPassword') {
                $issued.Add([pscustomobject]@{
                        SamAccountName    = $action.SamAccountName
                        TemporaryPassword = $plainPassword
                    })
            }
            Write-HelpdeskLog -LogPath $LogPath -Message "Completed $($action.Action) for $($action.SamAccountName)."
            $results.Add([pscustomobject]@{
                    SamAccountName = $action.SamAccountName
                    Action         = $action.Action
                    Mode           = 'Completed'
                    Error          = ''
                })
        }
        catch {
            Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message "Could not $($action.Action) $($action.SamAccountName): $($_.Exception.Message)"
            $results.Add([pscustomobject]@{
                    SamAccountName = $action.SamAccountName
                    Action         = $action.Action
                    Mode           = 'Failed'
                    Error          = $_.Exception.Message
                })
        }
    }

    if ($issued.Count -gt 0) {
        Write-HelpdeskCsv -Row @($issued.ToArray()) -Path $SecretPath
        Write-HelpdeskLog -LogPath $LogPath -Message "Wrote $($issued.Count) temporary passwords to $SecretPath. Deliver them through an approved channel and delete the file."
    }

    return , $results.ToArray()
}
