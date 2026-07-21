extends Node3D

@export var radius: float = 30.0
@export var height_res: int = 180
@export var width_res: int = 360
@export var num_plates: int = 12
@export var random_seed: int = 42
@export var show_plate_boundaries: bool = true
@export var color_by_plate: bool = true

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
	print("板块数: ", tectonics.num_plates)


func _build_terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var g = tectonics.grid
	var h: int = g.height
	var w: int = g.width

	# 预生成板块调色板
	var plate_colors: Array[Color] = []
	for i in tectonics.num_plates:
		var hue: float = fmod(i * 0.618033988749895, 1.0)
		plate_colors.append(Color.from_hsv(hue, 0.8, 0.95))

	for lat in h:
		for lon in w:
			var e: int = g.entity(lat, lon)
			var color: Color
			if color_by_plate:
				color = plate_colors[g.plates[e]]
			else:
				color = _calc_elevation_color(e, g)

			var t0 = float(lat) / h * PI
			var t1 = float(lat + 1) / h * PI
			var p0 = float(lon) / w * TAU
			var p1 = float(lon + 1) / w * TAU

			var v0 = PlanetMath.sphere_point(g.radius, t0, p0)
			var v1 = PlanetMath.sphere_point(g.radius, t0, p1)
			var v2 = PlanetMath.sphere_point(g.radius, t1, p0)
			var v3 = PlanetMath.sphere_point(g.radius, t1, p1)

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


func _calc_elevation_color(e: int, g) -> Color:
	var elev_min: float = INF
	var elev_max: float = -INF
	for v in g.elevations:
		if v < elev_min: elev_min = v
		if v > elev_max: elev_max = v
	var elev_range: float = max(elev_max - elev_min, 0.001)
	var t: float = (g.elevations[e] - elev_min) / elev_range
	return _elevation_color(t)


func _draw_boundaries():
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_set_color(Color(0, 0, 0))

	var g = tectonics.grid
	var h: int = g.height
	var w: int = g.width

	# 沿网格边缘画线
	for lat in h:
		for lon in w:
			var e: int = g.entity(lat, lon)
			var my_id: int = g.plates[e]

			var right_lon := (lon + 1) % w
			if g.get_plate(lat, right_lon) != my_id:
				var t0 := float(lat) / h * PI
				var t1 := float(lat + 1) / h * PI
				var p := float(right_lon) / w * TAU
				im.surface_add_vertex(PlanetMath.sphere_point(g.radius, t0, p))
				im.surface_add_vertex(PlanetMath.sphere_point(g.radius, t1, p))

			if lat + 1 < h and g.get_plate(lat + 1, lon) != my_id:
				var t := float(lat + 1) / h * PI
				var p0 := float(lon) / w * TAU
				var p1 := float(lon + 1) / w * TAU
				im.surface_add_vertex(PlanetMath.sphere_point(g.radius, t, p0))
				im.surface_add_vertex(PlanetMath.sphere_point(g.radius, t, p1))

	im.surface_end()
	add_child(mi)


func _get_elevation_range() -> String:
	var g = tectonics.grid
	var min_val := INF
	var max_val := -INF
	for v in g.elevations:
		if v < min_val: min_val = v
		if v > max_val: max_val = v
	return "%.3f ~ %.3f" % [min_val, max_val]
