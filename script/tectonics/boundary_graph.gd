class_name BoundaryGraph
extends RefCounted

## 边界图
## 邻接表存储板块间边界，支持从 grid 构建、查询、增删
## 阶段0：构建 + 查询；阶段4的合并/裂解会调用 add/remove

const _Boundary = preload("res://script/tectonics/boundary.gd")

var _boundaries: Array = []          # 按 id 索引的 Boundary 列表
var _adjacency: Dictionary = {}      # key = "a_b" (a<b) → boundary_id


func _init() -> void:
	pass


## 从 grid 构建边界图
## 遍历所有格子，检测相邻异板块对，聚合成 Boundary
## 与 planet_demo._draw_boundaries() 的边界检测逻辑一致（右邻 + 下邻）
## p_plates：板块数组（用于取旋转后的质心计算法向量），可为空（用 grid 重算）
func build_from_grid(p_grid, p_plates: Array = []) -> void:
	_boundaries.clear()
	_adjacency.clear()

	var h: int = p_grid.height
	var w: int = p_grid.width
	var next_id: int = 0

	# 临时存储：key = "a_b" (a<b) → segments Array
	var edge_map: Dictionary = {}

	for lat in h:
		for lon in w:
			var e: int = p_grid.entity(lat, lon)
			var my_id: int = p_grid.plates[e]

			# 右邻（经度环绕）
			var right_lon: int = (lon + 1) % w
			var right_id: int = p_grid.get_plate(lat, right_lon)
			if right_id != my_id:
				var key: String = _edge_key(my_id, right_id)
				if not edge_map.has(key):
					edge_map[key] = []
				edge_map[key].append(Vector3i(lat, lon, 0))

			# 下邻
			if lat + 1 < h:
				var down_id: int = p_grid.get_plate(lat + 1, lon)
				if down_id != my_id:
					var key2: String = _edge_key(my_id, down_id)
					if not edge_map.has(key2):
						edge_map[key2] = []
					edge_map[key2].append(Vector3i(lat, lon, 1))

	# 构建 Boundary 对象
	for key in edge_map.keys():
		var parts: PackedStringArray = key.split("_")
		var a: int = int(parts[0])
		var b: int = int(parts[1])
		var segs: Array = edge_map[key]

		var boundary: _Boundary = _Boundary.new(next_id, a, b)
		boundary.segments = segs
		boundary.length = float(segs.size())

		# 法向量：从 A 质心指向 B 质心的球面切向分量
		# 阶段2.5：优先用旋转后的 plate.centroid（p_plates 提供），否则从 grid 重算
		boundary.normal = _compute_normal(p_grid, a, b, p_plates)

		# 中点：所有段格子位置的平均，投影到球面
		boundary.midpoint = _compute_midpoint(p_grid, segs)

		_boundaries.append(boundary)
		_adjacency[key] = next_id
		next_id += 1


## 获取两个板块间的边界（不存在返回 null）
func get_boundary(p_a: int, p_b: int) -> _Boundary:
	var key: String = _edge_key(p_a, p_b)
	if not _adjacency.has(key):
		return null
	return _boundaries[_adjacency[key]]


## 获取某板块的所有边界 id
func boundaries_of(p_plate: int) -> Array[int]:
	var result: Array[int] = []
	for b in _boundaries:
		if b.plate_a == p_plate or b.plate_b == p_plate:
			result.append(b.id)
	return result


## 获取某板块的所有邻居板块 id
func neighbors_of(p_plate: int) -> Array[int]:
	var result: Array[int] = []
	for b in _boundaries:
		if b.plate_a == p_plate:
			result.append(b.plate_b)
		elif b.plate_b == p_plate:
			result.append(b.plate_a)
	return result


## 所有边界列表
func all() -> Array:
	return _boundaries


## 边界总数
func count() -> int:
	return _boundaries.size()


## 按 id 获取边界
func get_by_id(p_id: int) -> _Boundary:
	if p_id < 0 or p_id >= _boundaries.size():
		return null
	return _boundaries[p_id]


## 新增边界（阶段4 合并/裂解时用）
func add(p_a: int, p_b: int, p_grid, p_plates: Array = []) -> _Boundary:
	var key: String = _edge_key(p_a, p_b)
	if _adjacency.has(key):
		return _boundaries[_adjacency[key]]
	var boundary: _Boundary = _Boundary.new(_boundaries.size(), p_a, p_b)
	boundary.normal = _compute_normal(p_grid, p_a, p_b, p_plates)
	_boundaries.append(boundary)
	_adjacency[key] = boundary.id
	return boundary


## 删除边界（阶段4 合并时用）
func remove(p_a: int, p_b: int) -> void:
	var key: String = _edge_key(p_a, p_b)
	if not _adjacency.has(key):
		return
	var bid: int = _adjacency[key]
	_adjacency.erase(key)
	_boundaries[bid] = null  # 保留索引位置，置空


## 内部：生成边界键 "a_b"（a < b）
func _edge_key(p_a: int, p_b: int) -> String:
	var a: int = min(p_a, p_b)
	var b: int = max(p_a, p_b)
	return "%d_%d" % [a, b]


## 内部：计算从 A 指向 B 的球面切向法向量
## p_plates 非空时优先用旋转后的 plate.centroid；否则从 grid 重算
func _compute_normal(p_grid, p_a: int, p_b: int, p_plates: Array = []) -> Vector3:
	var ca: Vector3
	var cb: Vector3
	if p_plates.size() > max(p_a, p_b) and p_plates[p_a] != null and p_plates[p_b] != null:
		# 用旋转后的质心（阶段2.5）
		ca = p_plates[p_a].centroid.normalized()
		cb = p_plates[p_b].centroid.normalized()
	else:
		# 从 grid 重算（阶段0/1 兼容）
		ca = p_grid.plate_centroid(p_a)
		cb = p_grid.plate_centroid(p_b)
	var diff: Vector3 = cb - ca
	# 投影到 ca 处的切平面（减去径向分量）
	var radial: Vector3 = ca.normalized()
	var tangent: Vector3 = diff - diff.dot(radial) * radial
	if tangent.length() < 1e-6:
		return Vector3.ZERO
	return tangent.normalized()


## 内部：计算段 (lat, lon, dir) 的真实边界中点
## 与 planet_demo._rebuild_boundary_layer 的画线逻辑严格对应：
##   段 (lat, lon, dir=0)：格子 (lat,lon) 与右邻的共享经度边
##     边在纬度 lat_center(lat) = -90+(lat+0.5)*180/h，经度从 lon_center(lon) 到 lon_center(lon+1)
##     中点 = (lat_center(lat), lon_center(lon+0.5)) = (lat_center(lat), (lon+1)*360/w)
##   段 (lat, lon, dir=1)：格子 (lat,lon) 与下邻的共享纬度边
##     边在经度 lon_center(lon) = (lon+0.5)*360/w，纬度从 lat_center(lat) 到 lat_center(lat+1)
##     中点 = (lat_center(lat+0.5), lon_center(lon)) = (-90+(lat+1)*180/h, (lon+0.5)*360/w)
func _segment_midpoint(p_grid, p_seg: Vector3i) -> Vector3:
	var lat: int = p_seg.x
	var lon: int = p_seg.y
	var dir: int = p_seg.z
	var h: int = p_grid.height
	var w: int = p_grid.width
	var R: float = p_grid.radius
	if dir == 0:
		# 横向边中点：纬度 = lat_center(lat)，经度 = lon_edge(lon+1) = (lon+1)*360/w
		var lat_c: float = -90.0 + (float(lat) + 0.5) * (180.0 / h)
		var lon_edge: float = float(lon + 1) * (360.0 / w)
		return PlanetMath.lat_lon_to_cartesian(lat_c, lon_edge, R)
	else:
		# 纵向边中点：纬度 = lat_edge(lat+1) = -90+(lat+1)*180/h，经度 = lon_center(lon)
		var lat_edge: float = -90.0 + float(lat + 1) * (180.0 / h)
		var lon_c: float = (float(lon) + 0.5) * (360.0 / w)
		return PlanetMath.lat_lon_to_cartesian(lat_edge, lon_c, R)


## 内部：计算边界中点（球面稳健版 v3 — 中位数法）
## 关键：段中点的"向量平均"在长边界上会因向量互相抵消而方向不稳定
## 修复：用段列表的"中间段"的真实中点，相当于空间中位数
## 段是按 (lat, lon) 遍历顺序加入的，取中间索引 ≈ 沿边界走一半的位置
## 这保证：
##   1. 结果一定落在真实段上（不偏到板块内）
##   2. 结果位于边界的"长度中点"（直观符合"中点"语义）
##   3. 对任意边界长度都稳健，无数值不稳定
func _compute_midpoint(p_grid, p_segments: Array) -> Vector3:
	if p_segments.is_empty():
		return Vector3.ZERO
	var mid_idx: int = p_segments.size() / 2
	return _segment_midpoint(p_grid, p_segments[mid_idx]).normalized() * p_grid.radius
