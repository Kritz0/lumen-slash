# Builds the Steam Frame version and describes it in lumen-slash.json (beta: lumen-slash-beta.json).
#   tools\make_release.ps1                    build only
#   tools\make_release.ps1 -Version 1.0.1     set the version first
#   tools\make_release.ps1 -Publish           also commit, push and create the GitHub release
#   tools\make_release.ps1 -Beta ...          the same for the beta channel, from the git branch "beta"
# Stable is released from the branch "main". Players switch with "Beta version" in the game's options.
param([string]$Version = "", [string]$Notes = "", [switch]$Publish, [switch]$Beta, [string]$CommitTrailer = "")
$ErrorActionPreference = "Stop"
$godot = "C:\Tools\Godot4.8\Godot_v4.8-stable_win64_console.exe"
$root = Split-Path $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding($false)
$git = "C:\Program Files\Git\cmd\git.exe"
$channel = if ($Beta) { "beta" } else { "stable" }
$branch = if ($Beta) { "beta" } else { "main" }
if ($Publish) {
    $current = & $git -C $root rev-parse --abbrev-ref HEAD
    if ($current -ne $branch) { throw "A $channel release is made from the branch $branch, this is $current" }
}

$projectFile = "$root\project.godot"
$project = [IO.File]::ReadAllText($projectFile)
if ($Version) {
    if ($Version -notmatch "^\d+(\.\d+)*$") { throw "Version must look like 1.0.1" }
    $project = $project -replace 'config/version="[^"]*"', "config/version=`"$Version`""
}
$project = $project -replace 'config/channel="[^"]*"', "config/channel=`"$channel`""
[IO.File]::WriteAllText($projectFile, $project, $utf8)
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
$prefix = if ($Beta) { "LumenSlash-beta-" } else { "LumenSlash-" }
$download = "$prefix$Version-linux-arm64.zip"

$manifest = [ordered]@{
    schema = "framedrop.install/v1"
    name = if ($Beta) { "Lumen Slash Beta" } else { "Lumen Slash" }
    version = $Version
    files = @([ordered]@{ url = "https://raw.githubusercontent.com/$repo/dist/$download"; sha256 = $sha })
    frameport = [ordered]@{ description = "VR rhythm game: cut the blocks to the beat." }
}
$manifestFile = if ($Beta) { "lumen-slash-beta.json" } else { "lumen-slash.json" }
[IO.File]::WriteAllText("$root\$manifestFile", ($manifest | ConvertTo-Json -Depth 5), $utf8)
"built version $Version, $([Math]::Round((Get-Item $zipFile).Length / 1MB, 1)) MB: $zipFile"

if ($Publish) {
    $gh = "C:\Program Files\GitHub CLI\gh.exe"
    function Invoke-Checked($exe) { & $exe @args; if ($LASTEXITCODE) { throw "$exe $args failed" } }
    $title = if ($Beta) { "Lumen Slash $Version beta" } else { "Lumen Slash $Version" }
    $tag = if ($Beta) { "v$Version-beta" } else { "v$Version" }
    if (-not $Notes) { $Notes = $title }
    $kind = @(if ($Beta) { "--prerelease" })
    # the release first, so that the file the manifest points to exists when the manifest is pushed
    Invoke-Checked $git -C $root add -A
    $message = @("-m", "Release $Version $channel")
    if ($CommitTrailer) { $message += "-m", $CommitTrailer }
    & $git -C $root commit @message
    Invoke-Checked $git -C $root tag $tag
    Invoke-Checked $git -C $root push origin $tag
    Invoke-Checked $gh release create $tag $zipFile --repo $repo --title $title --notes $Notes @kind
    # one commit with only the newest zip of each channel, replaced every time, so the repository does not grow
    $blob = & $git -C $root hash-object -w $zipFile
    $env:GIT_INDEX_FILE = "$root\build\release\dist.index"
    try {
        if (Test-Path $env:GIT_INDEX_FILE) { Remove-Item $env:GIT_INDEX_FILE }
        # keep the other channel's zip
        Invoke-Checked $git -C $root fetch origin dist
        Invoke-Checked $git -C $root read-tree FETCH_HEAD
        $mine = if ($Beta) { "^LumenSlash-beta-" } else { "^LumenSlash-\d" }
        foreach ($old in @(& $git -C $root ls-files --cached) -match $mine) {
            Invoke-Checked $git -C $root update-index --force-remove $old
        }
        Invoke-Checked $git -C $root update-index --add --cacheinfo "100644,$blob,$download"
        $tree = & $git -C $root write-tree
    } finally { Remove-Item env:GIT_INDEX_FILE }
    $commit = & $git -C $root commit-tree $tree -m $title
    Invoke-Checked $git -C $root push --force origin "${commit}:refs/heads/dist"
    Invoke-Checked $git -C $root push origin $branch
    "published https://github.com/$repo/releases/tag/$tag"
}
