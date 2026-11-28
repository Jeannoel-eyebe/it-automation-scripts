BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
    $script:sample = Join-Path $PSScriptRoot '../../samples/ad-account-export.csv'
    $script:asOf = [datetime]'2026-11-28'
}

Describe 'Get-StaleAccountReport' {
    It 'classifies the fictional export as of 2026-11-28' {
        $log = New-TemporaryFile
        $findings = Get-StaleAccountReport -CsvPath $script:sample -InactiveDays 90 -AsOf $script:asOf -LogPath $log
        $findings.SamAccountName | Should -Be @(
            'ben.carter'
            'chen.wei'
            'dana.okoye'
            'gabriel.rossi'
            'hana.berg'
        )
        ($findings | Where-Object SamAccountName -EQ 'ben.carter').Reason | Should -Be 'Inactive;PasswordAge'
        ($findings | Where-Object SamAccountName -EQ 'ben.carter').RecommendedAction | Should -Match 'disable the account'
        ($findings | Where-Object SamAccountName -EQ 'chen.wei').Reason | Should -Be 'NeverLoggedOn;PasswordAge'
        ($findings | Where-Object SamAccountName -EQ 'dana.okoye').Reason | Should -Be 'Disabled;Inactive'
        ($findings | Where-Object SamAccountName -EQ 'hana.berg').Reason | Should -Be 'PasswordNeverSet'
        ($findings | Where-Object SamAccountName -EQ 'hana.berg').RecommendedAction | Should -Match 'change the password'
        Remove-Item -LiteralPath $log -Force
    }

    It 'counts the threshold day as stale and the day before as current' {
        $asOf = [datetime]'2026-11-28'
        $staleDay = $asOf.AddDays(-90).ToString('yyyy-MM-dd')
        $freshDay = $asOf.AddDays(-89).ToString('yyyy-MM-dd')
        $today = $asOf.ToString('yyyy-MM-dd')
        $file = New-TemporaryFile
        @"
SamAccountName,Enabled,LastLogonDate,WhenCreated,PasswordLastSet,Department
stale.user,true,$staleDay,2024-01-01,$today,Support
fresh.user,true,$freshDay,2024-01-01,$today,Support
"@ | Set-Content -LiteralPath $file -Encoding utf8
        $log = New-TemporaryFile
        $findings = Get-StaleAccountReport -CsvPath $file -InactiveDays 90 -AsOf $asOf -LogPath $log
        $findings.SamAccountName | Should -Be 'stale.user'
        $findings.DaysSinceLogon | Should -Be 90
    }

    It 'rejects a date it cannot parse' {
        $file = New-TemporaryFile
        @'
SamAccountName,Enabled,LastLogonDate,WhenCreated,PasswordLastSet
amina.diallo,true,yesterday,2024-01-01,2024-01-01
'@ | Set-Content -LiteralPath $file -Encoding utf8
        $log = New-TemporaryFile
        { Get-StaleAccountReport -CsvPath $file -AsOf $script:asOf -LogPath $log } | Should -Throw -ExpectedMessage '*Could not parse*'
    }
}
