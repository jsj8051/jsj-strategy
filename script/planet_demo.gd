extends Node3D

@export var radius: float = 30.0
@export var height_res: int = 180
@export var width_res: int = 360
@export var num_plates: int = 12
@export var random_seed: int = 42
@export var show_plate_boundaries: bool = true

var tectonics: PlateTectonics

func _ready():
	tectonics = PlateTectonics.new()
	tectonics.initialize(radius, height_res, width_res, num_plates, random_seed)

	var mesh = _build_terrain_mesh()
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	add_child(mi)

	if show_plate_boundaries:
		_draw_boundaries()

	print("地形范围: ", _get_elevation_range())
	print("板块数: ", num_plates)


func _build_terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var elev_min := INF
	var elev_max := -INF
	for lat in tectonics.height:
		for lon in tectonics.width:
			var v = tectonics.elevation[lat][lon]
			if v < elev_min: elev_min = v
			if v > elev_max: elev_max = v
	var elev_range = max(elev_max - elev_min, 0.001)

	for lat in tectonics.height:
		for lon in tectonics.width:
			var elev = tectonics.elevation[lat][lon]
			var t = (elev - elev_min) / elev_range
			var color = _elevation_color(t)

			var t0 = float(lat) / tectonics.height * PI
			var t1 = float(lat + 1) / tectonics.height * PI
			var p0 = float(lon) / tectonics.width * TAU
			var p1 = float(lon + 1) / tectonics.width * TAU

			var v0 = PlanetMath.sphere_point(tectonics.radius, t0, p0)
			var v1 = PlanetMath.sphere_point(tectonics.radius, t0, p1)
			var v2 = PlanetMath.sphere_point(tectonics.radius, t1, p0)
			var v3 = PlanetMath.sphere_point(tectonics.radius, t1, p1)

			var n0 = v0.normalized()
			var n2 = v2.normalized()
			var n1 = v1.normalized()
			var n3 = v3.normalized()

			st.set_normal(n0); st.set_color(color); st.add_vertex(v0)
			st.set_normal(n2); st.set_color(color); st.add_vertex(v2)
			st.set_normal(n1); st.set_color(color); st.add_vertex(v1)

			st.set_normal(n1); st.set_color(color); st.add_vertex(v1)
			st.set_normal(n2); st.set_color(color); st.add_vertex(v2)
			st.set_normal(n3); st.set_color(color); st.add_vertex(v3)

	return st.commit()


func _elevation_color(t: float) -> Color:
	# 深海 -> 浅海 -> 海岸 -> 平原 -> 丘陵 -> 高山 -> 雪山
	if t < 0.2:
		return Color(0.05, 0.05, 0.3).lerp(Color(0.1, 0.2, 0.6), t / 0.2)
	elif t < 0.4:
		return Color(0.1, 0.2, 0.6).lerp(Color(0.2, 0.5, 0.3), (t - 0.2) / 0.2)
	elif t < 0.6:
		return Color(0.2, 0.5, 0.3).lerp(Color(0.5, 0.7, 0.2), (t - 0.4) / 0.2)
	elif t < 0.8:
		return Color(0.5, 0.7, 0.2).lerp(Color(0.6, 0.4, 0.2), (t - 0.6) / 0.2)
	else:
		return Color(0.6, 0.4, 0.2).lerp(Color(1.0, 1.0, 1.0), (t - 0.8) / 0.2)


func _draw_boundaries():
	var boundary_verts: Array[Vector3] = []
	for lat in tectonics.height:
		for lon in tectonics.width:
			var my_id = tectonics.plate_id[lat][lon]
			for n in tectonics.get_neighbors(lat, lon):
				if tectonics.plate_id[n.lat][n.lon] != my_id:
					boundary_verts.append(tectonics.grid_centers[lat][lon])
					break

	if boundary_verts.is_empty():
		return

	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	im.surface_begin(Mesh.PRIMITIVE_POINTS)
	im.surface_set_color(Color(1, 1, 1))
	for p in boundary_verts:
		im.surface_add_vertex(p)
	im.surface_end()
	add_child(mi)


func _get_elevation_range() -> String:
	var min_val := INF
	var max_val := -INF
	for lat in tectonics.height:
		for lon in tectonics.width:
			var v = tectonics.elevation[lat][lon]
			if v < min_val: min_val = v
			if v > max_val: max_val = v
	return "%.3f ~ %.3f" % [min_val, max_val]
