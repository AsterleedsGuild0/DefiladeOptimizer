#requires -Version 7.0
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'archive'),
    [string]$Tag
)
$ErrorActionPreference = 'Stop'
$plugin = 'dfl/plugins/defilade_optimizer'
$version = (Get-Content -LiteralPath "$PSScriptRoot/$plugin/plugin.json" -Raw | ConvertFrom-Json).version
if ($version -isnot [string] -or $version -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?\z') {
    throw 'plugin.json 中的版本号无效。'
}
if ($PSBoundParameters.ContainsKey('Tag') -and ![string]::Equals($Tag, "v$version", [StringComparison]::Ordinal)) {
    throw [ArgumentException]::new("发布标签必须与 plugin.json 一致：v$version", 'Tag')
}
if (![IO.Path]::IsPathFullyQualified($OutputDirectory)) {
    throw [ArgumentException]::new('输出目录必须是绝对路径。', 'OutputDirectory')
}

$archive = "DefiladeOptimizer-v$version.zip"
$stage = [IO.Directory]::CreateDirectory((Join-Path $OutputDirectory ([guid]::NewGuid().ToString()))).FullName
try {
    $files = [ordered]@{"INSTALL.md" = "$PSScriptRoot/INSTALL.md"}
    $files['LICENSE'] = "$PSScriptRoot/LICENSE"
    foreach ($file in 'far_photo.gd','graphics.gd','main.gd','mid_photo.gd','network.gd','settings.gd','plugin.json') {
        $files["$plugin/$file"] = "$PSScriptRoot/$plugin/$file"
    }
    $timestamp = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
    $zip = [IO.Compression.ZipFile]::Open("$stage/$archive", 'Create')
    try {
        foreach ($name in $files.Keys) {
            $entry = $zip.CreateEntry($name)
            $entry.LastWriteTime = $timestamp
            $stream = $entry.Open()
            try {
                $source = [IO.File]::OpenRead($files[$name])
                try { $source.CopyTo($stream) } finally { $source.Dispose() }
            } finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }

    $sums = foreach ($name in $archive) {
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$stage/$name").Hash.ToLowerInvariant()
        "$hash  $name`n"
    }
    [IO.File]::WriteAllText("$stage/SHA256SUMS.txt", ($sums -join ''))
    foreach ($name in $archive, 'SHA256SUMS.txt') {
        [IO.File]::Move("$stage/$name", (Join-Path $OutputDirectory $name), $true)
    }
    $sums -join ''
} finally {
    [IO.Directory]::Delete($stage, $true)
}
