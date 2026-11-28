# Builds a new-user plan from a CSV. Directory changes run only with -Execute,
# and only after validation of every row. The default directory command calls
# the Active Directory cmdlets. Tests pass their own command so CI can prove
# the execute path without a domain controller.

function Test-OnboardingPersonName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Name
    )

    return $Name -match "^(?i)[\p{L}][\p{L}\p{M}'\.\- ]{0,49}$"
}

function Get-OnboardingUser {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Row,

        [Parameter(Mandatory)]
        [int]$RowNumber,

        [Parameter(Mandatory)]
        [string]$UpnSuffix
    )

    $givenName = Get-HelpdeskRowValue -Row $Row -Name 'FirstName'
    $surname = Get-HelpdeskRowValue -Row $Row -Name 'LastName'
    $department = Get-HelpdeskRowValue -Row $Row -Name 'Department'
    $title = Get-HelpdeskRowValue -Row $Row -Name 'Title'
    $organizationalUnit = Get-HelpdeskRowValue -Row $Row -Name 'OU'
    $sam = (Get-HelpdeskRowValue -Row $Row -Name 'SamAccountName').ToLowerInvariant()
    $manager = (Get-HelpdeskRowValue -Row $Row -Name 'ManagerSam').ToLowerInvariant()
    $email = Get-HelpdeskRowValue -Row $Row -Name 'Email'
    $groupText = Get-HelpdeskRowValue -Row $Row -Name 'Groups'
    $enabledText = Get-HelpdeskRowValue -Row $Row -Name 'Enabled'

    if ([string]::IsNullOrWhiteSpace($givenName) -and [string]::IsNullOrWhiteSpace($surname)) {
        throw "Row ${RowNumber}: the row is blank."
    }

    if (-not (Test-OnboardingPersonName -Name $givenName)) {
        throw "Row ${RowNumber}: FirstName '$givenName' must start with a letter and use only letters, spaces, hyphens, apostrophes, or periods."
    }

    if (-not (Test-OnboardingPersonName -Name $surname)) {
        throw "Row ${RowNumber}: LastName '$surname' must start with a letter and use only letters, spaces, hyphens, apostrophes, or periods."
    }

    if ([string]::IsNullOrWhiteSpace($sam)) {
        $sam = Get-SamAccountName -GivenName $givenName -Surname $surname
    }
    elseif (-not (Test-HelpdeskSamAccountName -SamAccountName $sam)) {
        throw "Row ${RowNumber}: SamAccountName '$sam' must be 2-20 characters, start with a letter, and use only lowercase letters, digits, periods, or hyphens."
    }

    if (-not [string]::IsNullOrWhiteSpace($manager) -and -not (Test-HelpdeskSamAccountName -SamAccountName $manager)) {
        throw "Row ${RowNumber}: ManagerSam '$manager' is not a valid SamAccountName."
    }

    if ($department -notmatch "^[\p{L}\p{N}\p{M} .,&()'/+\-]{1,80}$") {
        throw "Row ${RowNumber}: Department is required and contains unsupported characters."
    }

    if ($title -notmatch "^[\p{L}\p{N}\p{M} .,&()'/+\-]{1,80}$") {
        throw "Row ${RowNumber}: Title is required and contains unsupported characters."
    }

    if ($organizationalUnit -notmatch '^(?i)(OU|CN)=[^;]+(,\s*DC=[A-Za-z0-9-]+)+$') {
        throw "Row ${RowNumber}: OU must look like OU=Users,OU=Lab,DC=corp,DC=example,DC=local."
    }

    $groups = @()
    if (-not [string]::IsNullOrWhiteSpace($groupText)) {
        $groups = @(
            $groupText.Split(';') |
                ForEach-Object { $_.Trim() } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        )
        foreach ($group in $groups) {
            if ($group -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._()\-]{0,63}$') {
                throw "Row ${RowNumber}: group name '$group' has unsupported characters."
            }
        }
    }

    $enabled = ConvertTo-HelpdeskBool -Value $enabledText -Default $true -Label "Enabled value on row $RowNumber"
    if ([string]::IsNullOrWhiteSpace($email)) {
        $email = "$sam@$UpnSuffix"
    }
    elseif ($email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
        throw "Row ${RowNumber}: Email '$email' is not a valid address."
    }

    return [pscustomobject]@{
        RowNumber          = $RowNumber
        SamAccountName     = $sam
        UserPrincipalName  = "$sam@$UpnSuffix"
        GivenName          = $givenName
        Surname            = $surname
        DisplayName        = "$givenName $surname"
        Department         = $department
        Title              = $title
        ManagerSam         = $manager
        OrganizationalUnit = $organizationalUnit
        Groups             = $groups
        Enabled            = [bool]$enabled
        EmailAddress       = $email
    }
}

function Invoke-UserOnboarding {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$CsvPath,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$UpnSuffix = 'corp.example.local',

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

    if ($UpnSuffix -notmatch '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$') {
        throw "UpnSuffix '$UpnSuffix' must look like a DNS name, for example corp.example.local."
    }

    $rows = @(Read-HelpdeskCsv -Path $CsvPath -RequiredColumn @('FirstName', 'LastName', 'Department', 'Title', 'OU'))
    $users = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()
    $rowNumber = 1
    foreach ($row in $rows) {
        $rowNumber++
        try {
            $users.Add((Get-OnboardingUser -Row $row -RowNumber $rowNumber -UpnSuffix $UpnSuffix))
        }
        catch {
            $problems.Add($_.Exception.Message)
        }
    }

    $seen = @{}
    foreach ($user in $users) {
        if ($seen.ContainsKey($user.SamAccountName)) {
            $problems.Add("Duplicate SamAccountName '$($user.SamAccountName)' on rows $($seen[$user.SamAccountName]) and $($user.RowNumber).")
        }
        else {
            $seen[$user.SamAccountName] = $user.RowNumber
        }
    }

    if ($problems.Count -gt 0) {
        throw "Onboarding CSV failed validation:`n$($problems -join [Environment]::NewLine)"
    }

    $apply = $false
    if ($Execute) {
        $apply = [bool]$PSCmdlet.ShouldProcess($CsvPath, 'Create directory users from the CSV')
    }

    $useDefaultCommand = -not $PSBoundParameters.ContainsKey('DirectoryCommand')
    if ($apply -and $useDefaultCommand) {
        Import-ActiveDirectoryModule
        $DirectoryCommand = {
            param(
                $User,
                [System.Security.SecureString]$SecurePassword
            )
            $parameters = @{
                SamAccountName        = $User.SamAccountName
                UserPrincipalName     = $User.UserPrincipalName
                Name                  = $User.DisplayName
                GivenName             = $User.GivenName
                Surname               = $User.Surname
                DisplayName           = $User.DisplayName
                Department            = $User.Department
                Title                 = $User.Title
                Path                  = $User.OrganizationalUnit
                Enabled               = [bool]$User.Enabled
                AccountPassword       = $SecurePassword
                ChangePasswordAtLogon = $true
                EmailAddress          = $User.EmailAddress
            }
            New-ADUser @parameters
            if (-not [string]::IsNullOrWhiteSpace($User.ManagerSam)) {
                Set-ADUser -Identity $User.SamAccountName -Manager $User.ManagerSam
            }
            foreach ($group in @($User.Groups)) {
                if (-not [string]::IsNullOrWhiteSpace($group)) {
                    Add-ADGroupMember -Identity $group -Members $User.SamAccountName
                }
            }
        }
    }

    $issued = [System.Collections.Generic.List[object]]::new()
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($user in $users) {
        $createThisUser = $apply -and $PSCmdlet.ShouldProcess($user.SamAccountName, 'Create Active Directory user')
        if (-not $createThisUser) {
            Write-HelpdeskLog -LogPath $LogPath -Message "DRY-RUN would create user $($user.SamAccountName) ($($user.UserPrincipalName))."
            $results.Add([pscustomobject]@{
                    SamAccountName         = $user.SamAccountName
                    UserPrincipalName      = $user.UserPrincipalName
                    DisplayName            = $user.DisplayName
                    GivenName              = $user.GivenName
                    Surname                = $user.Surname
                    Department             = $user.Department
                    Title                  = $user.Title
                    ManagerSam             = $user.ManagerSam
                    OrganizationalUnit     = $user.OrganizationalUnit
                    Groups                 = ($user.Groups -join ';')
                    Enabled                = $user.Enabled
                    EmailAddress           = $user.EmailAddress
                    ChangePasswordAtLogon  = $true
                    Mode                   = 'DryRun'
                    Error                  = ''
                })
            continue
        }

        $plainPassword = New-TemporaryPassword
        $securePassword = Get-TemporarySecurePassword -Password $plainPassword
        try {
            & $DirectoryCommand $user $securePassword
            $issued.Add([pscustomobject]@{
                    SamAccountName    = $user.SamAccountName
                    TemporaryPassword = $plainPassword
                })
            Write-HelpdeskLog -LogPath $LogPath -Message "Created user $($user.SamAccountName). A temporary password was issued and must be changed at next logon."
            $results.Add([pscustomobject]@{
                    SamAccountName         = $user.SamAccountName
                    UserPrincipalName      = $user.UserPrincipalName
                    DisplayName            = $user.DisplayName
                    GivenName              = $user.GivenName
                    Surname                = $user.Surname
                    Department             = $user.Department
                    Title                  = $user.Title
                    ManagerSam             = $user.ManagerSam
                    OrganizationalUnit     = $user.OrganizationalUnit
                    Groups                 = ($user.Groups -join ';')
                    Enabled                = $user.Enabled
                    EmailAddress           = $user.EmailAddress
                    ChangePasswordAtLogon  = $true
                    Mode                   = 'Created'
                    Error                  = ''
                })
        }
        catch {
            Write-HelpdeskLog -LogPath $LogPath -Level ERROR -Message "Could not create $($user.SamAccountName): $($_.Exception.Message)"
            $results.Add([pscustomobject]@{
                    SamAccountName         = $user.SamAccountName
                    UserPrincipalName      = $user.UserPrincipalName
                    DisplayName            = $user.DisplayName
                    GivenName              = $user.GivenName
                    Surname                = $user.Surname
                    Department             = $user.Department
                    Title                  = $user.Title
                    ManagerSam             = $user.ManagerSam
                    OrganizationalUnit     = $user.OrganizationalUnit
                    Groups                 = ($user.Groups -join ';')
                    Enabled                = $user.Enabled
                    EmailAddress           = $user.EmailAddress
                    ChangePasswordAtLogon  = $true
                    Mode                   = 'Failed'
                    Error                  = $_.Exception.Message
                })
        }
    }

    if ($issued.Count -gt 0) {
        Write-HelpdeskCsv -Row @($issued.ToArray()) -Path $SecretPath
        Write-HelpdeskLog -LogPath $LogPath -Message "Wrote $($issued.Count) temporary passwords to $SecretPath. Deliver them through an approved channel and delete the file."
    }

    return , $results.ToArray()
}
