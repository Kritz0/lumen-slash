extends Node

## Autoload "Palette": the colours in use right now (a map may bring its own).
const PALETTES: Array = [
	[Color(1.0, 0.1, 0.16), Color(0.1, 0.5, 1.0)],
	[Color(1.0, 0.48, 0.06), Color(0.12, 0.95, 0.25)]]
const THEME_NAMES: Array[String] = ["Neon tunnel", "Storm"]
var COLORS: Array[Color] = [Color(1.0, 0.1, 0.16), Color(0.1, 0.5, 1.0)]
var theme := 0
var map_colors: Dictionary = {}
var env_col: Array[Color] = [Color(1.0, 0.1, 0.16), Color(0.1, 0.5, 1.0)]
var wall_color := Color(1.0, 0.1, 0.15)

