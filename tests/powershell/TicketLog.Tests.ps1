BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
}

Describe 'Export-TicketLog' {
    BeforeEach {
        $script:source = Join-Path ([System.IO.Path]::GetTempPath()) ("helpdesk-logs-" + [guid]::NewGuid().ToString('n'))
        $script:output = Join-Path ([System.IO.Path]::GetTempPath()) ("helpdesk-out-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $script:source, $script:output | Out-Null
        $script:older = Join-Path $script:source 'older.log'
        $script:newer = Join-Path $script:source 'newer.log'
        $script:ignored = Join-Path $script:source 'notes.exe'
        Set-Content -LiteralPath $script:older -Value 'older' -Encoding utf8
        Set-Content -LiteralPath $script:newer -Value 'newer' -Encoding utf8
        Set-Content -LiteralPath $script:ignored -Value 'skip' -Encoding utf8
        (Get-Item -LiteralPath $script:older).LastWriteTime = (Get-Date).AddHours(-2)
        (Get-Item -LiteralPath $script:newer).LastWriteTime = (Get-Date).AddMinutes(-5)
        $script:log = New-TemporaryFile
    }

    AfterEach {
        Remove-Item -LiteralPath $script:source, $script:output -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $script:log -Force -ErrorAction SilentlyContinue
    }

    It 'rejects a ticket number that is not in the expected form' {
        { Export-TicketLog -TicketNumber 'TICKET-1' -SourcePath $script:source -OutputDirectory $script:output -LogPath $script:log } | Should -Throw
    }

    It 'lists matching files and does not copy them' {
        $manifest = Export-TicketLog -TicketNumber 'INC0012345' -SourcePath $script:source -OutputDirectory $script:output -LogPath $script:log
        $manifest | Should -HaveCount 2
        $manifest[0].Source | Should -Be $script:newer
        $manifest.Mode | Should -Be @('DryRun', 'DryRun')
        (Get-ChildItem -LiteralPath $script:output -Force -ErrorAction SilentlyContinue | Measure-Object).Count | Should -Be 0
        Test-Path -LiteralPath $script:newer | Should -BeTrue
    }

    It 'copies the newest file and leaves the source in place' {
        $manifest = Export-TicketLog -TicketNumber 'INC0012345' -SourcePath $script:source -OutputDirectory $script:output -MaxFiles 1 -LogPath $script:log -Execute
        $manifest | Should -HaveCount 1
        $manifest.Mode | Should -Be 'Copied'
        Test-Path -LiteralPath $manifest.Archive | Should -BeTrue
        Test-Path -LiteralPath $script:newer | Should -BeTrue
        $expanded = Join-Path $script:output 'expanded'
        Expand-Archive -LiteralPath $manifest.Archive -DestinationPath $expanded
        Test-Path -LiteralPath (Join-Path $expanded 'newer.log') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $expanded 'older.log') | Should -BeFalse
    }
}
