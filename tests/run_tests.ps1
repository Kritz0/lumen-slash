# Runs the feature test without a headset. A window opens for about a minute and a half.
$godot = "C:\Tools\Godot4.8\Godot_v4.8-stable_win64_console.exe"
$project = Split-Path $PSScriptRoot
& $godot --path $project --xr-mode off --resolution 1280x720 --script res://tests/feature_test.gd -- --vr-sim
exit $LASTEXITCODE
