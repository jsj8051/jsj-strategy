class_name PlanetMath
extends Node

## 经纬度（角度）→ 三维坐标（Y轴为北极）
static func lat_lon_to_cartesian(lat_deg: float, lon_deg: float, radius: float) -> Vector3:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return Vector3(
		radius * cos(lat) * cos(lon),
		radius * sin(lat),
		radius * cos(lat) * sin(lon)
	)

## 球坐标（弧度）→ 三维坐标（theta=0北极, PI南极）
static func sphere_point(radius: float, theta: float, phi: float) -> Vector3:
	return Vector3(
		radius * sin(theta) * cos(phi),
		radius * cos(theta),
		radius * sin(theta) * sin(phi)
	)
	
## 反算：三维坐标 → 经纬度（角度）
static func cartesian_to_lat_lon(pos: Vector3) -> Vector2:
	var r := pos.length()
	if r == 0:
		return Vector2.ZERO
	var lat := rad_to_deg(asin(pos.y / r))
	var lon := rad_to_deg(atan2(pos.z, pos.x))
	return Vector2(lat, lon)

## 球面角度距离（弧度）
static func angular_distance(a: Vector3, b: Vector3) -> float:
	return atan2((a.cross(b)).length(), a.dot(b))

## 生成经纬球体 Mesh
static func generate_lat_long_sphere(radius: float, rings: int, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for lat in range(rings + 1):
		var theta := float(lat) * PI / float(rings)
		for lon in range(segments + 1):
			var phi := float(lon) * 2.0 * PI / float(segments)

			var x := radius * sin(theta) * cos(phi)
			var y := radius * cos(theta)
			var z := radius * sin(theta) * sin(phi)

			var pos := Vector3(x, y, z)
			var normal := pos.normalized()
			var uv := Vector2(float(lon) / float(segments), 1.0 - float(lat) / float(rings))

			st.set_uv(uv)
			st.set_normal(normal)
			st.add_vertex(pos)

	for lat in range(rings):
		for lon in range(segments):
			var current := lat * (segments + 1) + lon
			var next := current + segments + 1

			st.add_index(current)
			st.add_index(next)
			st.add_index(current + 1)

			st.add_index(current + 1)
			st.add_index(next)
			st.add_index(next + 1)

	st.generate_normals()
	return st.commit()
