class_name Dust
extends MultiMeshInstance3D

## Small white specks that float past (shaders/dust.gdshader). They stay out of the space the blocks
## fly through. Made at start: the shader reads place and size of each one from its custom data.

const COUNT := 420
const SEED := 23
const DEPTH := 60.0  # as far as they are spread along the track, the same as in the shader
const BIG_EVERY := 14  # every so many is a brighter, bigger "star"


func _ready() -> void:
	var specks := make_specks()
	multimesh.instance_count = specks.size()
	for i in specks.size():
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		multimesh.set_instance_custom_data(i, specks[i])


# x, y, z and size of every speck, the same every time
static func make_specks() -> Array[Color]:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var specks: Array[Color] = []
	for i in COUNT:
		var x := rng.randf_range(-6.0, 6.0)
		var y := rng.randf_range(-0.8, 6.0)
		if absf(x) < 1.4 and y < 2.6:
			y += 2.8  # not where the blocks come
		var size := rng.randf_range(0.02, 0.055) if i % BIG_EVERY else rng.randf_range(0.08, 0.13)
		specks.append(Color(x, y, rng.randf() * DEPTH, size))
	return specks
