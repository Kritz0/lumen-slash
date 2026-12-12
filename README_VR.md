# VR (Steam Frame)

Status: written, NOT tested with a headset.

## Run on the PC, streamed to the headset (recommended)
1. Connect the Steam Frame to this PC (Steam Link / SteamVR) and make SteamVR the active OpenXR runtime
   (SteamVR -> Settings -> Developer -> "Set SteamVR as OpenXR runtime").
2. Run `play_vr.bat`. It starts Godot with `--xr-mode on`. The game is VR only.

## Controls in VR
- Menu: point a controller at a button, press the trigger.
- Play: controllers are the sabers (left red, right blue). Menu button = back to the menu.
- The note grid shifts a little with your headset height (standing/seated).
- Cutting a block the wrong way or hitting a bomb gives a haptic pulse; a missed block does not vibrate.
- Cutting a bomb ends the song ("Bomb ends song" in the options; off = only energy and combo are lost).

## Standalone on the headset
Not set up. It would need a Godot Linux export (matching the device CPU) plus export templates, and the
renderer likely switched to Mobile with the glow/rods reduced. Untested.

## If something is wrong
- Black view / no VR: Godot prints "OpenXR ..." lines in the console; check the runtime setting above.
- If no headset is found, the game shows a message and closes.

## Credits
Ideas (swept hit tests along the saber, pause via menu button, UI pointer with hit marker, button just-pressed handling) were studied from OpenSaberPlus (https://github.com/arpruss/OpenSaberPlus, MIT license). The code here is written independently.
