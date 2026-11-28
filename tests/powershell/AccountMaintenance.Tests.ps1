BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
    $script:sample = Join-Path $PSScriptRoot '../../samples/account-actions.csv'
}

Describe 'Invoke-AccountMaintenance' {
    It 'plans every sample action and does not write passwords' {
        $log = New-TemporaryFile
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        $results = Invoke-AccountMaintenance -CsvPath $script:sample -LogPath $log -SecretPath $passwords
        $results.Action | Should -Be @('Unlock', 'ResetPassword', 'Enable', 'Disable')
        $results.Mode | Should -Be @('DryRun', 'DryRun', 'DryRun', 'DryRun')
        Test-Path -LiteralPath $passwords | Should -BeFalse
        (Get-Content -LiteralPath $log -Raw) | Should -Match 'DRY-RUN would ResetPassword ben.carter'
        Remove-Item -LiteralPath $log -Force
    }

    It 'rejects an unknown action' {
        $file = New-TemporaryFile
        Set-Content -LiteralPath $file -Value "SamAccountName,Action`namina.diallo,Delete" -Encoding utf8
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-AccountMaintenance -CsvPath $file -LogPath $log -SecretPath $passwords } | Should -Throw -ExpectedMessage '*Action*'
    }

    It 'requires RSAT before the default execute path runs' {
        $log = New-TemporaryFile
        $passwords = New-TemporaryFile
        { Invoke-AccountMaintenance -CsvPath $script:sample -LogPath $log -SecretPath $passwords -Execute } | Should -Throw -ExpectedMessage '*ActiveDirectory*'
    }

    It 'resets a password through the directory command without logging it' {
        $log = New-TemporaryFile
        $passwords = Join-Path ([System.IO.Path]::GetTempPath()) ("pw-" + [guid]::NewGuid().ToString('n') + '.csv')
        $calls = [System.Collections.Generic.List[string]]::new()
        $command = {
            param($Action, $SamAccountName, $SecurePassword)
            $calls.Add("${Action}:${SamAccountName}")
            if ($Action -eq 'ResetPassword' -and $SecurePassword -isnot [System.Security.SecureString]) {
                throw 'ResetPassword requires a SecureString.'
            }
        }.GetNewClosure()

        $results = Invoke-AccountMaintenance -CsvPath $script:sample -LogPath $log -SecretPath $passwords -Execute -DirectoryCommand $command
        $results.Mode | Should -Be @('Completed', 'Completed', 'Completed', 'Completed')
        $calls | Should -Contain 'Unlock:amina.diallo'
        $calls | Should -Contain 'ResetPassword:ben.carter'
        $issued = Import-Csv -LiteralPath $passwords
        $issued.SamAccountName | Should -Be 'ben.carter'
        (Get-Content -LiteralPath $log -Raw) | Should -Not -Match ([regex]::Escape($issued.TemporaryPassword))
        Remove-Item -LiteralPath $log, $passwords -Force
    }
}
