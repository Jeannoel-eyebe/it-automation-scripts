BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
}

Describe 'New-TemporaryPassword' {
    It 'meets length and complexity rules' {
        1..20 | ForEach-Object {
            $password = New-TemporaryPassword -Length 16
            $password.Length | Should -Be 16
            [regex]::IsMatch($password, '[a-z]') | Should -BeTrue
            [regex]::IsMatch($password, '[A-Z]') | Should -BeTrue
            [regex]::IsMatch($password, '[0-9]') | Should -BeTrue
            [regex]::IsMatch($password, '[^A-Za-z0-9]') | Should -BeTrue
            [regex]::IsMatch($password, '[0OIl1]') | Should -BeFalse
        }
    }

    It 'honors a longer requested length' {
        (New-TemporaryPassword -Length 24).Length | Should -Be 24
    }
}

Describe 'Get-SamAccountName' {
    It 'builds a lowercase sam and drops punctuation' {
        Get-SamAccountName -GivenName 'Marie-Claire' -Surname 'Ngo' | Should -Be 'marieclaire.ngo'
    }

    It 'refuses a name that cannot produce a sam' {
        { Get-SamAccountName -GivenName '---' -Surname 'Ngo' } | Should -Throw -ExpectedMessage '*SamAccountName*'
    }
}

Describe 'Get-SafeCleanupPath' {
    It 'refuses the filesystem root' {
        { Get-SafeCleanupPath -Path '/' } | Should -Throw -ExpectedMessage '*root*'
    }

    It 'refuses the home directory itself' {
        { Get-SafeCleanupPath -Path $HOME } | Should -Throw -ExpectedMessage '*home*'
    }

    It 'allows a private subdirectory' {
        $folder = Join-Path ([System.IO.Path]::GetTempPath()) ("helpdesk-safe-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        try {
            $resolved = Get-SafeCleanupPath -Path $folder
            $resolved | Should -Be ([System.IO.Path]::GetFullPath($folder))
        }
        finally {
            Remove-Item -LiteralPath $folder -Recurse -Force
        }
    }
}

Describe 'Write-HelpdeskLog' {
    It 'creates the log file and keeps the message' {
        $log = Join-Path ([System.IO.Path]::GetTempPath()) ("helpdesk-" + [guid]::NewGuid().ToString('n') + '.log')
        try {
            Write-HelpdeskLog -LogPath $log -Message 'Dry run started'
            (Get-Content -LiteralPath $log -Raw) | Should -Match '\[INFO\] Dry run started'
        }
        finally {
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }
}
