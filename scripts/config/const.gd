class_name Const
extends RefCounted

## Fixed values of the game: sizes, timing windows, layout. Change them here.
## Rhythm-slash game, original code and procedurally generated visuals.
## Songs are downloaded from BeatSaver at runtime (see library/song_library.gd); nothing is bundled.
## VR only (OpenXR, controllers = sabers).  -- --vr-sim runs it without a headset for tests.

const SPACING := 0.6
const BASE_Y := 0.85
const NJS_STEP := 0.02
const SPAWN_DIST := 45.0
const HIT_WINDOW := 0.15
const MIN_SWING := 1.6
const SWIPE_TIME := 0.35  # how long the swing through a chain head still counts for its links
const CUT_TOLERANCE := 0.35  # cosine: about 70 degrees to either side of the arrow
const NOTE_SIZE := 0.5
const ARC_ALPHA := 0.28  # how strong the connecting arcs are
const RUNWAY_END := 0.4  # centre of the platform the player stands on
const RUNWAY_LEN := 150.0
const PRE_ROLL := 2.0
const BLADE_LEN := 1.0
const DIFFS: Array[String] = ["Easy", "Normal", "Hard", "Expert", "ExpertPlus"]
enum State { MENU, PLAYING, DONE }
enum Kind { NOTE, BOMB, LINK }
const UI_QUAD := Vector2(4.4, 2.3)
const UI_SIZE := Vector2(1760, 920)
const UI_RADIUS := 2.3
# ---------------------------------------------------------------- 90/360 degree lanes (VR only)
const PIVOT := Vector3(0, 0, 0.4)

