extends Node3D

@export var radius: float = 5.0
@export var rings: int = 18    # 纬度分割（对应 height）
@export var segments: int = 36 # 经度分割（对应 width）
@export var auto_build: bool = true

func _ready():
	if auto_build:
		build()

func build():
	for c in get_children():
		c.queue_free()

	var mesh = PlanetMath.generate_lat_long_sphere(radius, rings, segments)
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.4, 0.8)
	mesh.surface_set_material(0, mat)
	add_child(mi)
