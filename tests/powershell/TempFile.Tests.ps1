BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
}

Describe 'Clear-TempFile' {
    BeforeEach {
        $script:folder = Join-Path ([System.IO.Path]::GetTempPath()) ("helpdesk-clean-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $script:folder | Out-Null
        $script:oldFile = Join-Path $script:folder 'old.tmp'
        $script:newFile = Join-Path $script:folder 'new.tmp'
        Set-Content -LiteralPath $script:oldFile -Value 'old' -Encoding utf8
        Set-Content -LiteralPath $script:newFile -Value 'new' -Encoding utf8
        (Get-Item -LiteralPath $script:oldFile).LastWriteTime = (Get-Date).AddDays(-30)
        $script:log = New-TemporaryFile
    }

    AfterEach {
        Remove-Item -LiteralPath $script:folder -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $script:log -Force -ErrorAction SilentlyContinue
    }

    It 'lists aged files and leaves them in place' {
        $summary = Clear-TempFile -Path $script:folder -OlderThanDays 7 -LogPath $script:log
        $summary.Mode | Should -Be 'DryRun'
        $summary.CandidateCount | Should -Be 1
        Test-Path -LiteralPath $script:oldFile | Should -BeTrue
        Test-Path -LiteralPath $script:newFile | Should -BeTrue
        (Get-Content -LiteralPath $script:log -Raw) | Should -Match 'DRY-RUN would delete'
    }

    It 'deletes only the aged files when -Execute is set' {
        $summary = Clear-TempFile -Path $script:folder -OlderThanDays 7 -LogPath $script:log -Execute
        $summary.Mode | Should -Be 'Executed'
        $summary.RemovedCount | Should -Be 1
        Test-Path -LiteralPath $script:oldFile | Should -BeFalse
        Test-Path -LiteralPath $script:newFile | Should -BeTrue
    }
}
