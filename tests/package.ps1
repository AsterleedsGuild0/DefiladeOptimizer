param([string]$OutputDirectory = "$PSScriptRoot/../archive")
$ErrorActionPreference = 'Stop'
$plugin = 'dfl/plugins/defilade_optimizer'
$version = (Get-Content "$PSScriptRoot/../$plugin/plugin.json" -Raw | ConvertFrom-Json).version
$name = "DefiladeOptimizer-v$version.zip"
$hash = (Get-FileHash "$OutputDirectory/$name").Hash.ToLowerInvariant()
if ((Get-Content "$OutputDirectory/SHA256SUMS.txt" -Raw).Trim() -cne "$hash  $name") { throw 'Checksum mismatch' }
$expected = @('INSTALL.md','LICENSE',"$plugin/plugin.json")
$expected += Get-ChildItem "$PSScriptRoot/../$plugin/*.gd" | ForEach-Object { "$plugin/$($_.Name)" }
$zip = [IO.Compression.ZipFile]::OpenRead("$OutputDirectory/$name")
try {
    if (Compare-Object $expected $zip.Entries.FullName -CaseSensitive) { throw 'Unexpected archive contents' }
    foreach ($entry in $zip.Entries) {
        $inputStream = $entry.Open()
        try { $actual = Get-FileHash -InputStream $inputStream } finally { $inputStream.Dispose() }
        if ($actual.Hash -ne (Get-FileHash "$PSScriptRoot/../$($entry.FullName)").Hash) { throw $entry.FullName }
    }
} finally { $zip.Dispose() }
try {
    & "$PSScriptRoot/../package.ps1" -Tag "v$version-wrong"
    throw 'Accepted mismatched tag'
} catch [ArgumentException] { if ($_.Exception.ParamName -ne 'Tag') { throw } }
