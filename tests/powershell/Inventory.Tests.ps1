BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
}

Describe 'Get-SystemInventory' {
    It 'returns the local machine without changing it' {
        $info = Get-SystemInventory
        $info.ComputerName | Should -Not -BeNullOrEmpty
        $info.OsCaption | Should -Not -BeNullOrEmpty
        $info.LogicalProcessors | Should -BeGreaterThan 0
        $info.MemoryMB | Should -BeGreaterThan 0
        $info.DiskSummary | Should -Match 'GB'
        $info.CollectedAtUtc | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
    }
}
