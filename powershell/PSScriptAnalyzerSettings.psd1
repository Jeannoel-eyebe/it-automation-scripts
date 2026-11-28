@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # The repo is UTF-8 without a BOM so Bash, Python, and Linux editors agree.
        'PSUseBOMForUnicodeEncodedFile'
    )
}
