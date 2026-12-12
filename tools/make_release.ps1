# Builds the Steam Frame version and describes it in lumen-slash.json.
#   tools\make_release.ps1                    build only
#   tools\make_release.ps1 -Version 1.0.1     set the version first
#   tools\make_release.ps1 -Publish           also commit, push and create the GitHub release
param([string]$Version = "", [string]$Notes = "", [switch]$Publish)
$ErrorActionPreference = "Stop"
$godot = "C:\Tools\Godot4.8\Godot_v4.8-stable_win64_console.exe"
$root = Split-Path $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)

$projectFile = "$root\project.godot"
$project = [IO.File]::ReadAllText($projectFile)
if ($Version) {
    if ($Version -notmatch "^\d+(\.\d+)*$") { throw "Version must look like 1.0.1" }
    $project = $project -replace 'config/version="[^"]*"', "config/version=`"$Version`""
    [IO.File]::WriteAllText($projectFile, $project, $utf8)
}
$Version = [regex]::Match($project, 'config/version="([^"]*)"').Groups[1].Value
$repo = [regex]::Match($project, 'config/repository="([^"]*)"').Groups[1].Value
if (-not $repo) { throw "Set application/config/repository in project.godot, for example name/lumen-slash" }

# export
$out = "$root\build\steamframe\LumenSlash"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out, "$root\build\release" | Out-Null
$run = Start-Process $godot -ArgumentList "--headless", "--path", "`"$root`"", "--xr-mode", "off", "--export-release", "`"Steam Frame`"", "`"$out\LumenSlash.arm64`"" -NoNewWindow -Wait -PassThru
if ($run.ExitCode -ne 0 -or -not (Test-Path "$out\LumenSlash.arm64") -or -not (Test-Path "$out\LumenSlash.pck")) { throw "Export failed" }

# zip with forward slashes (Compress-Archive writes backslashes, which Linux does not understand)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zipFile = "$root\build\release\LumenSlash-linux-arm64.zip"
if (Test-Path $zipFile) { Remove-Item $zipFile -Force }
$zip = [IO.Compression.ZipFile]::Open($zipFile, "Create")
try {
    foreach ($name in "LumenSlash.arm64", "LumenSlash.pck") {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, "$out\$name", "LumenSlash/$name") | Out-Null
    }
} finally { $zip.Dispose() }
$sha = (Get-FileHash $zipFile -Algorithm SHA256).Hash.ToLower()

# FrameDrop names a download after the address it ends up at. A release asset redirects to an address
# without file name, so the install buttons use a copy on the branch "dist", which has no redirect.
$download = "LumenSlash-$Version-linux-arm64.zip"

$manifest = [ordered]@{
    schema = "framedrop.install/v1"
    name = "Lumen Slash"
    version = $Version
    files = @([ordered]@{ url = "https://raw.githubusercontent.com/$repo/dist/$download"; sha256 = $sha })
    frameport = [ordered]@{ description = "VR rhythm game: cut the blocks to the beat." }
}
[IO.File]::WriteAllText("$root\lumen-slash.json", ($manifest | ConvertTo-Json -Depth 5), $utf8)
"built version $Version, $([Math]::Round((Get-Item $zipFile).Length / 1MB, 1)) MB: $zipFile"

if ($Publish) {
    $git = "C:\Program Files\Git\cmd\git.exe"
    $gh = "C:\Program Files\GitHub CLI\gh.exe"
    function Invoke-Checked($exe) { & $exe @args; if ($LASTEXITCODE) { throw "$exe $args failed" } }
    if (-not $Notes) { $Notes = "Lumen Slash $Version" }
    # the release first, so that the file the manifest points to exists when the manifest is pushed
    Invoke-Checked $git -C $root add -A
    & $git -C $root commit -m "Release $Version"
    Invoke-Checked $git -C $root tag "v$Version"
    Invoke-Checked $git -C $root push origin "v$Version"
    Invoke-Checked $gh release create "v$Version" $zipFile --repo $repo --title "Lumen Slash $Version" --notes $Notes
    # one commit with only the zip, replaced every time, so the repository does not grow
    $blob = & $git -C $root hash-object -w $zipFile
    $env:GIT_INDEX_FILE = "$root\build\release\dist.index"
    try {
        if (Test-Path $env:GIT_INDEX_FILE) { Remove-Item $env:GIT_INDEX_FILE }
        Invoke-Checked $git -C $root update-index --add --cacheinfo "100644,$blob,$download"
        $tree = & $git -C $root write-tree
    } finally { Remove-Item env:GIT_INDEX_FILE }
    $commit = & $git -C $root commit-tree $tree -m "Lumen Slash $Version"
    Invoke-Checked $git -C $root push --force origin "${commit}:refs/heads/dist"
    Invoke-Checked $git -C $root push origin main
    "published https://github.com/$repo/releases/tag/v$Version"
}
