class_name Easing
extends RefCounted

## The easing curves of the map format.


# The map format's easing types: 0 linear, then In / Out / InOut of Quad, Sine, Cubic, Quart,
# Quint, Expo, Circ, Back, Elastic, Bounce (1-30). 100-102 are the game's own variants of the
# last three InOut curves; the standard curves stand in for them.
static func apply_ease(e: int, w: float) -> float:
	if e >= 100:
		e = [24, 27, 30][clampi(e - 100, 0, 2)]
	if e <= 0 or e > 30 or w <= 0.0 or w >= 1.0:
		return clampf(w, 0.0, 1.0)
	var family := (e - 1) / 3
	match (e - 1) % 3:
		0: return _ease_in(family, w)
		1: return 1.0 - _ease_in(family, 1.0 - w)
	if family == 7:  # Back and Elastic use their own constants for InOut
		var k := 1.70158 * 1.525
		var x := 2.0 * w
		if w < 0.5:
			return x * x * ((k + 1.0) * x - k) / 2.0
		x -= 2.0
		return (x * x * ((k + 1.0) * x + k) + 2.0) / 2.0
	if family == 8:
		var wave := sin((20.0 * w - 11.125) * TAU / 4.5)
		if w < 0.5:
			return -pow(2.0, 20.0 * w - 10.0) * wave / 2.0
		return pow(2.0, -20.0 * w + 10.0) * wave / 2.0 + 1.0
	return _ease_in(family, 2.0 * w) / 2.0 if w < 0.5 else 1.0 - _ease_in(family, 2.0 - 2.0 * w) / 2.0


static func _ease_in(family: int, w: float) -> float:
	if w <= 0.0 or w >= 1.0:
		return clampf(w, 0.0, 1.0)
	match family:
		0: return w * w
		1: return 1.0 - cos(w * PI / 2.0)
		2: return w * w * w
		3: return pow(w, 4.0)
		4: return pow(w, 5.0)
		5: return pow(2.0, 10.0 * w - 10.0)
		6: return 1.0 - sqrt(1.0 - w * w)
		7: return 2.70158 * w * w * w - 1.70158 * w * w
		8: return -pow(2.0, 10.0 * w - 10.0) * sin((10.0 * w - 10.75) * TAU / 3.0)
	# bounce: the mirrored "out" curve
	var x := 1.0 - w
	var y := 0.0
	if x < 1.0 / 2.75:
		y = 7.5625 * x * x
	elif x < 2.0 / 2.75:
		x -= 1.5 / 2.75
		y = 7.5625 * x * x + 0.75
	elif x < 2.5 / 2.75:
		x -= 2.25 / 2.75
		y = 7.5625 * x * x + 0.9375
	else:
		x -= 2.625 / 2.75
		y = 7.5625 * x * x + 0.984375
	return 1.0 - y

