$scripts = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '../../powershell') -Filter '*.ps1' -File)

Describe 'Comment-based help' {
    It 'documents <_.Name>' -ForEach $scripts {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile(
            $_.FullName,
            [ref]$tokens,
            [ref]$parseErrors
        )
        $parseErrors | Should -BeNullOrEmpty
        $help = Get-Help -Full -Name $_.FullName
        $help.Synopsis | Should -Not -BeNullOrEmpty
        $help.Synopsis | Should -Not -BeLike "$($_.Name)*"
        $help.description.Text | Should -Not -BeNullOrEmpty
        @($help.examples.example).Count | Should -BeGreaterThan 0
        @($help.parameters.parameter).Count | Should -BeGreaterThan 0
        foreach ($parameter in $ast.ParamBlock.Parameters) {
            $name = $parameter.Name.VariablePath.UserPath
            $help.parameters.parameter.Name | Should -Contain $name
        }
    }
}
