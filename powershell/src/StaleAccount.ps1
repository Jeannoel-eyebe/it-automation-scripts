# Classifies accounts from a directory export.
# This report does not disable or delete anything. A technician reviews the
# recommended action and then uses Invoke-AccountMaintenance.ps1 if a change
# is actually approved.

function Get-StaleAccountFinding {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Account,

        [Parameter(Mandatory)]
        [datetime]$AsOf,

        [Parameter(Mandatory)]
        [int]$InactiveDays
    )

    $reasons = [System.Collections.Generic.List[string]]::new()
    $daysSinceLogon = $null
    $daysSincePassword = $null

    if (-not $Account.Enabled) {
        $reasons.Add('Disabled')
    }

    if ($null -eq $Account.LastLogonDate) {
        $createdAge = [int]($AsOf.Date - $Account.WhenCreated.Date).TotalDays
        if ($createdAge -ge $InactiveDays) {
            $reasons.Add('NeverLoggedOn')
        }
    }
    else {
        $daysSinceLogon = [int]($AsOf.Date - $Account.LastLogonDate.Date).TotalDays
        if ($daysSinceLogon -ge $InactiveDays) {
            $reasons.Add('Inactive')
        }
    }

    if ($null -eq $Account.PasswordLastSet) {
        if ($Account.Enabled) {
            $reasons.Add('PasswordNeverSet')
        }
    }
    else {
        $daysSincePassword = [int]($AsOf.Date - $Account.PasswordLastSet.Date).TotalDays
        if ($Account.Enabled -and $daysSincePassword -ge $InactiveDays) {
            $reasons.Add('PasswordAge')
        }
    }

    if ($reasons.Count -eq 0) {
        return $null
    }

    $action = 'Review the account with the manager.'
    if ($reasons -contains 'Disabled') {
        $action = 'Leave the account disabled. Confirm with the manager before deleting it.'
    }
    elseif ($reasons -contains 'NeverLoggedOn') {
        $action = 'Confirm the person still needs the account before they start.'
    }
    elseif ($reasons -contains 'Inactive') {
        $action = 'Confirm with the manager, then disable the account if it is unused.'
    }
    elseif ($reasons -contains 'PasswordAge' -or $reasons -contains 'PasswordNeverSet') {
        $action = 'Have the user change the password, or reset it and require a change at next logon.'
    }

    return [pscustomobject]@{
        SamAccountName       = $Account.SamAccountName
        Enabled              = $Account.Enabled
        Department           = $Account.Department
        LastLogonDate        = Format-HelpdeskDay -Date $Account.LastLogonDate
        DaysSinceLogon       = $daysSinceLogon
        PasswordLastSet      = Format-HelpdeskDay -Date $Account.PasswordLastSet
        DaysSincePasswordSet = $daysSincePassword
        Reason               = ($reasons -join ';')
        RecommendedAction    = $action
    }
}

function ConvertTo-StaleAccount {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Row,

        [Parameter(Mandatory)]
        [int]$RowNumber,

        [Parameter(Mandatory)]
        [datetime]$AsOf
    )

    $sam = (Get-HelpdeskRowValue -Row $Row -Name 'SamAccountName').ToLowerInvariant()
    if (-not (Test-HelpdeskSamAccountName -SamAccountName $sam)) {
        throw "Row ${RowNumber}: SamAccountName '$sam' is not valid."
    }

    $enabled = ConvertTo-HelpdeskBool -Value (Get-HelpdeskRowValue -Row $Row -Name 'Enabled') -Default $false -Label "Enabled value on row $RowNumber"
    $lastLogon = ConvertTo-HelpdeskDate -Value (Get-HelpdeskRowValue -Row $Row -Name 'LastLogonDate') -Label "LastLogonDate on row $RowNumber"
    $created = ConvertTo-HelpdeskDate -Value (Get-HelpdeskRowValue -Row $Row -Name 'WhenCreated') -Label "WhenCreated on row $RowNumber"
    $passwordSet = ConvertTo-HelpdeskDate -Value (Get-HelpdeskRowValue -Row $Row -Name 'PasswordLastSet') -Label "PasswordLastSet on row $RowNumber"
    if ($null -eq $created) {
        throw "Row ${RowNumber}: WhenCreated is required."
    }

    $latestAllowed = $AsOf.Date.AddDays(1)
    foreach ($candidate in @($lastLogon, $created, $passwordSet)) {
        if ($null -ne $candidate -and $candidate.Date -gt $latestAllowed) {
            throw "Row ${RowNumber}: a date is after the report date $($AsOf.ToString('yyyy-MM-dd'))."
        }
    }

    return [pscustomobject]@{
        SamAccountName  = $sam
        Enabled         = [bool]$enabled
        Department      = Get-HelpdeskRowValue -Row $Row -Name 'Department'
        LastLogonDate   = $lastLogon
        WhenCreated     = $created
        PasswordLastSet = $passwordSet
    }
}

function Get-StaleAccountReport {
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

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    $required = @('SamAccountName', 'Enabled', 'LastLogonDate', 'WhenCreated', 'PasswordLastSet')
    $rows = @(Read-HelpdeskCsv -Path $CsvPath -RequiredColumn $required)
    $problems = [System.Collections.Generic.List[string]]::new()
    $accounts = [System.Collections.Generic.List[object]]::new()
    $rowNumber = 1
    foreach ($row in $rows) {
        $rowNumber++
        try {
            $accounts.Add((ConvertTo-StaleAccount -Row $row -RowNumber $rowNumber -AsOf $AsOf))
        }
        catch {
            $problems.Add($_.Exception.Message)
        }
    }

    if ($problems.Count -gt 0) {
        throw "Stale-account CSV failed validation:`n$($problems -join [Environment]::NewLine)"
    }

    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($account in $accounts) {
        $finding = Get-StaleAccountFinding -Account $account -AsOf $AsOf -InactiveDays $InactiveDays
        if ($null -ne $finding) {
            $findings.Add($finding)
        }
    }

    Write-HelpdeskLog -LogPath $LogPath -Message "Stale-account report as of $($AsOf.ToString('yyyy-MM-dd')) found $($findings.Count) of $($accounts.Count) accounts at the $InactiveDays day mark."
    return , $findings.ToArray()
}
