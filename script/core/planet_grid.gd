class_name PlanetGrid
extends RefCounted

## ECS 风格格子数据容器
##
## 每个格子 = 一个 entity，数据以组件（Component）方式存储
## 组件 = 扁平 Packed*Array，连续内存，高性能遍历

enum CrustType { PRIMORDIAL = 0, OCEANIC = 1, CONTINENTAL = 2 }

## 网格尺寸
var height: int
var width: int
var radius: float

## 组件（Packed*Array，按 entity 索引连续存储）
var plates: PackedInt32Array       # 板块编号
var crusts: PackedByteArray        # 地壳类型 (CrustType)
var elevations: PackedFloat32Array # 地形高度
var positions: PackedVector3Array  # 球面三维坐标
var crust_thickness: PackedFloat32Array # 地壳厚度 (km)
var density: PackedFloat32Array        # 地壳密度 (g/cm³)
var ages: PackedFloat32Array           # 地壳年龄 (Myr)


## 初始化网格
func initialize(p_radius: float, p_height: int, p_width: int):
	radius = p_radius
	height = p_height
	width = p_width
	var count: int = height * width

	plates.resize(count)
	crusts.resize(count)
	crust_thickness.resize(count)
	density.resize(count)
	elevations.resize(count)
	positions.resize(count)
	ages.resize(count)

	for lat in height:
		var lat_deg: float = -90.0 + (float(lat) + 0.5) * (180.0 / float(height))
		for lon in width:
			var e: int = entity(lat, lon)
			var lon_deg: float = (float(lon) + 0.5) * (360.0 / float(width))
			positions[e] = PlanetMath.lat_lon_to_cartesian(lat_deg, lon_deg, radius)
			plates[e] = 0
			crusts[e] = CrustType.PRIMORDIAL
			crust_thickness[e] = 25.0
			density[e] = 2.8
			elevations[e] = 0.0
			ages[e] = 0.0


# ── Entity 索引 ──────────────────────────────────────

## lat/lon → 扁平索引
func entity(lat: int, lon: int) -> int:
	return lat * width + lon

## 扁平索引 → {lat, lon}
func coords(e: int) -> Vector2i:
	return Vector2i(e / width, e % width)


# ── 组件访问 ──────────────────────────────────────────

func get_plate(lat: int, lon: int) -> int:
	return plates[entity(lat, lon)]
func set_plate(lat: int, lon: int, v: int):
	plates[entity(lat, lon)] = v

func get_plate_e(e: int) -> int:
	return plates[e]
func set_plate_e(e: int, v: int):
	plates[e] = v

func get_elevation(lat: int, lon: int) -> float:
	return elevations[entity(lat, lon)]
func set_elevation(lat: int, lon: int, v: float):
	elevations[entity(lat, lon)] = v

func get_elevation_e(e: int) -> float:
	return elevations[e]
func set_elevation_e(e: int, v: float):
	elevations[e] = v

func get_position(lat: int, lon: int) -> Vector3:
	return positions[entity(lat, lon)]

func get_position_e(e: int) -> Vector3:
	return positions[e]

func get_crust_thickness(lat: int, lon: int) -> float:
	return crust_thickness[entity(lat, lon)]
func set_crust_thickness(lat: int, lon: int, v: float):
	crust_thickness[entity(lat, lon)] = v

func get_crust_thickness_e(e: int) -> float:
	return crust_thickness[e]
func set_crust_thickness_e(e: int, v: float):
	crust_thickness[e] = v

func get_density(lat: int, lon: int) -> float:
	return density[entity(lat, lon)]
func set_density(lat: int, lon: int, v: float):
	density[entity(lat, lon)] = v

func get_density_e(e: int) -> float:
	return density[e]
func set_density_e(e: int, v: float):
	density[e] = v

func get_age(lat: int, lon: int) -> float:
	return ages[entity(lat, lon)]
func set_age(lat: int, lon: int, v: float):
	ages[entity(lat, lon)] = v

func get_age_e(e: int) -> float:
	return ages[e]
func set_age_e(e: int, v: float):
	ages[e] = v

func get_crust_type(lat: int, lon: int) -> int:
	return crusts[entity(lat, lon)]
func set_crust_type(lat: int, lon: int, v: int):
	crusts[entity(lat, lon)] = v

func get_crust_type_e(e: int) -> int:
	return crusts[e]
func set_crust_type_e(e: int, v: int):
	crusts[e] = v


# ── 邻域 ──────────────────────────────────────────────

## 返回 4 邻域的 entity 索引列表
func neighbors(lat: int, lon: int) -> Array[int]:
	var result: Array[int] = []
	var lon_left: int = (lon - 1 + width) % width
	var lon_right: int = (lon + 1) % width

	if lat > 0:
		result.append(entity(lat - 1, lon))
	if lat + 1 < height:
		result.append(entity(lat + 1, lon))
	if not _is_pole(lat):
		result.append(entity(lat, lon_left))
		result.append(entity(lat, lon_right))
	return result

func neighbors_e(e: int) -> Array[int]:
	var c: Vector2i = coords(e)
	return neighbors(c.x, c.y)

func _is_pole(lat: int) -> bool:
	return lat == 0 or lat == height - 1


# ── 批量操作 ──────────────────────────────────────────

## 遍历所有 entity 执行函数
func for_each(callback: Callable):
	for e in plates.size():
		callback.call(e)

## 获取某板块的所有 entity 数量
func plate_size(pid: int) -> int:
	var count: int = 0
	for v in plates:
		if v == pid:
			count += 1
	return count

## 获取某板块的质心（球面稳健版）
## 关键：线性向量平均在大板块上会因向量互相抵消而方向不稳定
## 修复：先算平均方向，再在该板块的格子中找最接近此方向的真实格子位置
## 这保证质心标记一定落在该板块内部
func plate_centroid(pid: int) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0
	var first_pos: Vector3 = Vector3.ZERO
	for e in plates.size():
		if plates[e] == pid:
			if count == 0:
				first_pos = positions[e]
			sum += positions[e]
			count += 1
	if count == 0:
		return Vector3.UP
	# 平均方向（若 sum 接近零则方向不稳定，但下面的搜索仍会返回一个真实格子）
	var avg_dir: Vector3 = sum.normalized()
	# 在该板块所有格子中找方向最接近 avg_dir 的，作为稳健质心
	var best_pos: Vector3 = first_pos
	var best_dot: float = -INF
	for e in plates.size():
		if plates[e] == pid:
			var d: float = positions[e].normalized().dot(avg_dir)
			if d > best_dot:
				best_dot = d
				best_pos = positions[e]
	return best_pos.normalized()
