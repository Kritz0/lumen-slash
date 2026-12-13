class_name VolumetricFog
extends MultiMeshInstance3D

## Fog with depth, imitated by sheets behind each other along the track (shaders/fog_layer.gdshader):
## Godot's mobile renderer has no real volumetric fog. More sheets look deeper and cost more.

const SHEETS := 5
const STRENGTH := 0.7  # of all sheets together
const NEAREST := 5.0  # metres ahead
const FARTHEST := 40.0


func _ready() -> void:
	multimesh.instance_count = SHEETS
	for i in SHEETS:
		var z := -lerpf(NEAREST, FARTHEST, float(i) / float(SHEETS - 1))
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0, 2.0, z)))
	(material_override as ShaderMaterial).set_shader_parameter("density", STRENGTH / float(SHEETS))


# the fog takes the colour of the map's light
func tint(col: Color) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("color", col.lerp(Color.WHITE, 0.25))
