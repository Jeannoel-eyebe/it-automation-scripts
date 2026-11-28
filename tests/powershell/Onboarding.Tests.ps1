BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
    $script:sample = Join-Path $PSScriptRoot '../../samples/new-users.csv'
    $script:scriptPath = Join-Path $PSScriptRoot '../../powershell/New-UserOnboarding.ps1'
}

Describe 'Invoke-UserOnboarding' {
    It 'plans the fictional sample and does not create a password file' {
        $log = New-TemporaryFile
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        $plan = Invoke-UserOnboarding -CsvPath $script:sample -LogPath $log -SecretPath $passwords
        $plan | Should -HaveCount 4
        $plan.Mode | Should -Be @('DryRun', 'DryRun', 'DryRun', 'DryRun')
        ($plan | Where-Object SamAccountName -EQ 'marieclaire.ngo').UserPrincipalName | Should -Be 'marieclaire.ngo@corp.example.local'
        ($plan | Where-Object SamAccountName -EQ 'owen.brooks').Enabled | Should -BeFalse
        $plan.OrganizationalUnit | Should -Contain 'OU=Users,OU=Lab,DC=corp,DC=example,DC=local'
        Test-Path -LiteralPath $passwords | Should -BeFalse
        (Get-Content -LiteralPath $log -Raw) | Should -Match 'DRY-RUN would create user amina.diallo'
        Remove-Item -LiteralPath $log -Force
    }

    It 'rejects a missing column before any plan is returned' {
        $file = New-TemporaryFile
        Set-Content -LiteralPath $file -Value "FirstName,LastName`nAmina,Diallo" -Encoding utf8
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-UserOnboarding -CsvPath $file -LogPath $log -SecretPath $passwords } | Should -Throw -ExpectedMessage '*missing required columns*'
    }

    It 'rejects a duplicate SamAccountName' {
        $file = New-TemporaryFile
        @'
FirstName,LastName,SamAccountName,Department,Title,OU
Amina,Diallo,amina.diallo,Support,Tech,"OU=Users,DC=corp,DC=example,DC=local"
Ben,Carter,amina.diallo,Support,Tech,"OU=Users,DC=corp,DC=example,DC=local"
'@ | Set-Content -LiteralPath $file -Encoding utf8
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-UserOnboarding -CsvPath $file -LogPath $log -SecretPath $passwords } | Should -Throw -ExpectedMessage '*Duplicate SamAccountName*'
    }

    It 'rejects a malformed organizational unit' {
        $file = New-TemporaryFile
        @'
FirstName,LastName,Department,Title,OU
Amina,Diallo,Support,Tech,Users
'@ | Set-Content -LiteralPath $file -Encoding utf8
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-UserOnboarding -CsvPath $file -LogPath $log -SecretPath $passwords } | Should -Throw -ExpectedMessage '*OU must look like*'
    }

    It 'stays a dry run when -Execute is combined with -WhatIf' {
        $log = New-TemporaryFile
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        $plan = Invoke-UserOnboarding -CsvPath $script:sample -LogPath $log -SecretPath $passwords -Execute -WhatIf
        $plan.Mode | Select-Object -Unique | Should -Be 'DryRun'
        Test-Path -LiteralPath $passwords | Should -BeFalse
    }

    It 'tells the operator when RSAT is missing' {
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-UserOnboarding -CsvPath $script:sample -LogPath $log -SecretPath $passwords -Execute } | Should -Throw -ExpectedMessage '*ActiveDirectory*'
    }

    It 'issues passwords only for users the directory command accepts' {
        $log = New-TemporaryFile
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        $seen = [System.Collections.Generic.List[string]]::new()
        $command = {
            param($User, $SecurePassword)
            if ($SecurePassword -isnot [System.Security.SecureString]) {
                throw 'Expected a SecureString.'
            }
            if ($User.SamAccountName -eq 'ben.carter') {
                throw 'Lab directory rejected ben.carter.'
            }
            $seen.Add($User.SamAccountName)
        }.GetNewClosure()

        $plan = Invoke-UserOnboarding -CsvPath $script:sample -LogPath $log -SecretPath $passwords -Execute -DirectoryCommand $command
        ($plan | Where-Object SamAccountName -EQ 'amina.diallo').Mode | Should -Be 'Created'
        ($plan | Where-Object SamAccountName -EQ 'ben.carter').Mode | Should -Be 'Failed'
        $seen | Should -Not -Contain 'ben.carter'
        $issued = Import-Csv -LiteralPath $passwords
        $issued.SamAccountName | Should -Not -Contain 'ben.carter'
        $issued.SamAccountName | Should -Contain 'amina.diallo'
        $logText = Get-Content -LiteralPath $log -Raw
        foreach ($row in $issued) {
            $logText | Should -Not -Match ([regex]::Escape($row.TemporaryPassword))
            $row.TemporaryPassword | Should -Match '[a-z]'
            $row.TemporaryPassword | Should -Match '[A-Z]'
            $row.TemporaryPassword | Should -Match '[0-9]'
        }
        $plan[0].PSObject.Properties.Name | Should -Not -Contain 'TemporaryPassword'
        Remove-Item -LiteralPath $log, $passwords -Force
    }
}

Describe 'New-UserOnboarding.ps1' {
    It 'writes a dry-run plan from the command line' {
        $log = New-TemporaryFile
        $plan = Join-Path ([System.IO.Path]::GetTempPath()) ("plan-" + [guid]::NewGuid().ToString('n') + '.csv')
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        & pwsh -NoProfile -File $script:scriptPath -CsvPath $script:sample -LogPath $log -PlanPath $plan -SecretPath $passwords
        $LASTEXITCODE | Should -Be 0
        (Import-Csv -LiteralPath $plan) | Should -HaveCount 4
        Test-Path -LiteralPath $passwords | Should -BeFalse
        Remove-Item -LiteralPath $log, $plan -Force
    }
}
