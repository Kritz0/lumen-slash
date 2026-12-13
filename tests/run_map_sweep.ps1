param([string]$Godot = "C:\Tools\Godot4.8\Godot_v4.8-stable_win64_console.exe", [string]$Only = "", [int]$Parts = 4)
# Plays every installed map from start to end (tests/map_sweep.gd), without a window and in several
# processes side by side. Takes a while. The logs land next to the project in build/map_sweep.*
$project = Split-Path $PSScriptRoot -Parent
$log = Join-Path $project "build\map_sweep"
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
Remove-Item "$log.*" -ErrorAction SilentlyContinue
if ($Only) { $Parts = 1 }
$running = foreach ($part in 1..$Parts) {
	$list = @("--path", "`"$project`"", "--xr-mode", "off", "--headless", "--script", "res://tests/map_sweep_entry.gd", "--", "--vr-sim", "--part=$part/$Parts")
	if ($Only) { $list += "--only=$Only" }
	Start-Process $Godot -ArgumentList $list -RedirectStandardOutput "$log.$part.txt" -RedirectStandardError "$log.$part.err" -PassThru -NoNewWindow
}
$running | Wait-Process
$out = Get-Content "$log.*.txt"
$out | Where-Object { $_ -match '^SWEEP (FAIL|finished)' }
"charts played: $(@($out | Where-Object { $_ -match '^SWEEP played' }).Count), failures: $(@($out | Where-Object { $_ -match '^SWEEP FAIL' }).Count), parts finished: $(@($out | Where-Object { $_ -match '^SWEEP finished' }).Count) of $Parts"
"script or shader errors: $(@(Get-Content "$log.*.err" | Where-Object { $_ -match 'SCRIPT ERROR|SHADER ERROR|^ERROR: Condition' }).Count)"