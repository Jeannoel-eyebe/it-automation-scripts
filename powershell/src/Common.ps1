# Shared helpers for the personal helpdesk lab scripts.
# These functions validate input, write logs, and refuse unsafe cleanup paths.
# They do not talk to a real directory by themselves.

function Write-HelpdeskLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [Parameter()]
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO',

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    $stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss')
    $line = "$stamp [$Level] $Message"
    $directory = Split-Path -Parent $LogPath
    $savedWhatIf = $WhatIfPreference
    try {
        $WhatIfPreference = $false
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }

        Add-Content -LiteralPath $LogPath -Value $line -Encoding utf8
    }
    finally {
        $WhatIfPreference = $savedWhatIf
    }

    Write-Information -MessageData $line -InformationAction Continue
}

function Write-HelpdeskCsv {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Row,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $savedWhatIf = $WhatIfPreference
    try {
        $WhatIfPreference = $false
        $directory = Split-Path -Parent $Path
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }

        $Row | Export-Csv -LiteralPath $Path -Encoding utf8
    }
    finally {
        $WhatIfPreference = $savedWhatIf
    }
}

function Confirm-HelpdeskCsvColumn {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory)]
        [ValidateCount(1, 50)]
        [string[]]$RequiredColumn
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "CSV file not found: $Path"
    }

    $headerLine = Get-Content -LiteralPath $Path -TotalCount 1 -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($headerLine)) {
        throw "CSV file is empty: $Path"
    }

    $headerLine = $headerLine.TrimStart([char]0xFEFF)
    $headers = @(
        $headerLine.Split(',') | ForEach-Object { $_.Trim().Trim('"').Trim("'") }
    )
    $missing = @($RequiredColumn | Where-Object { $headers -notcontains $_ })
    if ($missing.Count -gt 0) {
        throw "CSV is missing required columns: $($missing -join ', '). File: $Path"
    }
}

function Read-HelpdeskCsv {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory)]
        [ValidateCount(1, 50)]
        [string[]]$RequiredColumn
    )

    Confirm-HelpdeskCsvColumn -Path $Path -RequiredColumn $RequiredColumn
    $raw = Import-Csv -LiteralPath $Path -Encoding utf8
    if ($null -eq $raw) {
        throw "CSV has no data rows: $Path"
    }

    return @($raw)
}

function Get-HelpdeskRowValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Row,

        [Parameter(Mandatory)]
        [string]$Name
    )

    $property = $Row.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }

    return ([string]$property.Value).Trim()
}

function ConvertTo-HelpdeskBool {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter()]
        [bool]$Default = $true,

        [Parameter()]
        [string]$Label = 'value'
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $Default
    }

    switch ($Value.Trim().ToLowerInvariant()) {
        'true' { return $true }
        'yes' { return $true }
        '1' { return $true }
        'enabled' { return $true }
        'false' { return $false }
        'no' { return $false }
        '0' { return $false }
        'disabled' { return $false }
        default { throw "Expected a true/false $Label, got '$Value'." }
    }
}

function ConvertTo-HelpdeskDate {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory)]
        [string]$Label
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $null
    }

    $formats = @(
        'yyyy-MM-dd'
        'yyyy-MM-ddTHH:mm:ss'
        'yyyy-MM-dd HH:mm:ss'
        'MM/dd/yyyy'
        'M/d/yyyy'
    )
    $trimmed = $Value.Trim()
    foreach ($format in $formats) {
        try {
            return [datetime]::ParseExact(
                $trimmed,
                $format,
                [System.Globalization.CultureInfo]::InvariantCulture
            )
        }
        catch {
            continue
        }
    }

    throw "Could not parse $Label date '$Value'. Use yyyy-MM-dd."
}

function Get-SamAccountName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$GivenName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Surname
    )

    $given = ($GivenName.ToLowerInvariant() -replace '[^a-z0-9]', '')
    $surname = ($Surname.ToLowerInvariant() -replace '[^a-z0-9]', '')
    if ([string]::IsNullOrWhiteSpace($given) -or [string]::IsNullOrWhiteSpace($surname)) {
        throw "Could not generate a SamAccountName from '$GivenName $Surname'. Provide SamAccountName explicitly."
    }

    $sam = "$given.$surname"
    if ($sam.Length -gt 20) {
        $sam = $sam.Substring(0, 20).TrimEnd('.')
    }

    if ($sam -notmatch '^[a-z][a-z0-9.-]{1,19}$') {
        throw "Generated SamAccountName '$sam' is not valid. Provide SamAccountName explicitly."
    }

    return $sam
}

function Test-HelpdeskSamAccountName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$SamAccountName
    )

    return $SamAccountName -match '^[a-z][a-z0-9.-]{1,19}$'
}

function New-TemporaryPassword {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions',
        '',
        Justification = 'Generates a password string and does not change local or directory state.'
    )]
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateRange(12, 128)]
        [int]$Length = 16
    )

    $lower = 'abcdefghijkmnopqrstuvwxyz'.ToCharArray()
    $upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ'.ToCharArray()
    $digits = '23456789'.ToCharArray()
    $special = '!@#$%*-_+?'.ToCharArray()
    $alphabet = $lower + $upper + $digits + $special
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()

    try {
        $choose = {
            param([char[]]$Set)
            $limit = 256 - (256 % $Set.Length)
            $buffer = [byte[]]::new(1)
            do {
                $random.GetBytes($buffer)
            } while ($buffer[0] -ge $limit)

            return $Set[$buffer[0] % $Set.Length]
        }

        $chars = [System.Collections.Generic.List[char]]::new()
        $chars.Add((& $choose $lower))
        $chars.Add((& $choose $upper))
        $chars.Add((& $choose $digits))
        $chars.Add((& $choose $special))
        for ($index = 4; $index -lt $Length; $index++) {
            $chars.Add((& $choose $alphabet))
        }

        for ($index = $chars.Count - 1; $index -gt 0; $index--) {
            $limit = 256 - (256 % ($index + 1))
            $buffer = [byte[]]::new(1)
            do {
                $random.GetBytes($buffer)
            } while ($buffer[0] -ge $limit)

            $swapIndex = $buffer[0] % ($index + 1)
            $current = $chars[$index]
            $chars[$index] = $chars[$swapIndex]
            $chars[$swapIndex] = $current
        }

        return -join $chars
    }
    finally {
        $random.Dispose()
    }
}

function Get-TemporarySecurePassword {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingConvertToSecureStringWithPlainText',
        '',
        Justification = 'New-ADUser and Set-ADAccountPassword require a SecureString. The value is generated in memory and is not written to the log.'
    )]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword',
        '',
        Justification = 'This helper only wraps a generated temporary password in a SecureString. Callers do not log the original string.'
    )]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Password
    )

    return ConvertTo-SecureString -String $Password -AsPlainText -Force
}

function Get-SafeCleanupPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Cleanup path does not exist or is not a directory: $Path"
    }

    $item = Get-Item -LiteralPath $Path -Force
    if ($item.LinkType) {
        throw "Refusing to clean a symbolic link or junction: $Path"
    }

    if (-not $item.PSIsContainer) {
        throw "Cleanup path is not a directory: $Path"
    }

    $full = [System.IO.Path]::GetFullPath($item.FullName)
    $trimmed = $full.TrimEnd('\', '/')
    $root = [System.IO.Path]::GetPathRoot($full)
    $rootTrimmed = $root.TrimEnd('\', '/')
    if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed -eq $rootTrimmed) {
        throw "Refusing to clean a filesystem root ($full)."
    }

    $homeCandidates = @($env:HOME, $env:USERPROFILE) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    foreach ($homeCandidate in $homeCandidates) {
        if (Test-Path -LiteralPath $homeCandidate) {
            $homeFull = [System.IO.Path]::GetFullPath((Resolve-Path -LiteralPath $homeCandidate).Path).TrimEnd('\', '/')
            if ($trimmed -eq $homeFull) {
                throw "Refusing to clean the home directory itself ($full)."
            }
        }
    }

    $exactDeny = @(
        '/etc', '/usr', '/bin', '/sbin', '/lib', '/lib64', '/boot', '/home', '/root',
        '/var', '/sys', '/proc', '/dev', '/opt', '/System', '/Applications', '/Users'
    )
    $normalized = $trimmed.Replace('\', '/').TrimEnd('/')
    foreach ($denied in $exactDeny) {
        if ($normalized.Equals($denied, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to clean a protected directory ($full)."
        }
    }

    $parent = Split-Path -Path $trimmed -Parent
    $parentTrimmed = $parent.TrimEnd('\', '/')
    if ($parentTrimmed -eq $rootTrimmed) {
        $leaf = (Split-Path -Path $trimmed -Leaf).ToLowerInvariant()
        $protected = @(
            'windows', 'users', 'program files', 'program files (x86)', 'programdata',
            'system volume information', '$recycle.bin', 'etc', 'usr', 'bin', 'sbin',
            'lib', 'lib64', 'boot', 'home', 'root', 'var', 'sys', 'proc', 'dev', 'opt',
            'system', 'applications'
        )
        if ($protected -contains $leaf) {
            throw "Refusing to clean a protected directory ($full)."
        }
    }

    return $full
}

function Import-ActiveDirectoryModule {
    [CmdletBinding()]
    param()

    $available = @(Get-Module -ListAvailable -Name ActiveDirectory)
    if ($available.Count -eq 0) {
        throw 'The ActiveDirectory module is not installed. Install RSAT (Active Directory Domain Services tools) and run -Execute from a management host that can reach the lab domain. The dry-run path does not need RSAT.'
    }

    Import-Module -Name ActiveDirectory -ErrorAction Stop
}

function Format-HelpdeskDay {
    [CmdletBinding()]
    param(
        [Parameter()]
        $Date
    )

    if ($null -eq $Date) {
        return ''
    }

    return ([datetime]$Date).ToString('yyyy-MM-dd')
}
