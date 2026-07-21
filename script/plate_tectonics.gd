class_name PlateTectonics
extends RefCounted

enum CrustType { OCEANIC, CONTINENTAL }

var radius: float
var height: int
var width: int
var num_plates: int

## 每个格子的板块编号 [height][width] -> int
var plate_id: Array
## 每个格子的地壳类型 [height][width] -> CrustType
var crust_type: Array
## 每个格子的地形高度 [height][width] -> float
var elevation: Array
## 每个格子的三维坐标 [height][width] -> Vector3
var grid_centers: Array

## 各板块种子点位置 [num_plates] -> Vector3
var plate_centers: Array
## 各板块角速度向量 [num_plates] -> Vector3
var plate_angular_vel: Array
## 各板块地壳类型 [num_plates] -> CrustType
var plate_crust_type: Array


func initialize(p_radius: float, p_height: int, p_width: int, p_num_plates: int, p_seed: int = 0):
	radius = p_radius
	height = p_height
	width = p_width
	num_plates = max(p_num_plates, 3)

	plate_id = []
	crust_type = []
	elevation = []
	grid_centers = []

	for lat_idx in height:
		plate_id.append([])
		crust_type.append([])
		elevation.append([])
		grid_centers.append([])

		var lat_deg := -90.0 + (float(lat_idx) + 0.5) * (180.0 / float(height))

		for lon_idx in width:
			plate_id[lat_idx].append(0)
			crust_type[lat_idx].append(CrustType.OCEANIC)
			elevation[lat_idx].append(0.0)

			var lon_deg := (float(lon_idx) + 0.5) * (360.0 / float(width))
			grid_centers[lat_idx].append(
				PlanetMath.lat_lon_to_cartesian(lat_deg, lon_deg, radius)
			)

	generate_plates(p_seed)
	assign_plate_properties(p_seed)
	compute_terrain(p_seed)


func generate_plates(seed: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed

	# Fibonacci 球体算法生成均匀种子点
	var golden_ratio := PI * (3.0 - sqrt(5.0))
	plate_centers = []
	for i in num_plates:
		var y := 1.0 - (float(i) / float(num_plates - 1 if num_plates > 1 else 1)) * 2.0
		var r := sqrt(1.0 - y * y)
		var theta := golden_ratio * float(i)
		var pos := Vector3(
			r * cos(theta),
			y,
			r * sin(theta)
		) * radius
		plate_centers.append(pos)

	# Voronoi 分配：每个格子归入最近种子
	for lat_idx in height:
		for lon_idx in width:
			var best_idx := 0
			var best_dist := PlanetMath.angular_distance(grid_centers[lat_idx][lon_idx], plate_centers[0])

			for i in range(1, num_plates):
				var d := PlanetMath.angular_distance(grid_centers[lat_idx][lon_idx], plate_centers[i])
				if d < best_dist:
					best_dist = d
					best_idx = i

			plate_id[lat_idx][lon_idx] = best_idx


func assign_plate_properties(seed: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed + 1  # 不同种子，避免与撒种重复

	plate_angular_vel = []
	plate_crust_type = []

	for i in num_plates:
		# 随机旋转轴方向（球面均匀分布）
		var theta := rng.randf() * PI
		var phi := rng.randf() * TAU
		var axis := Vector3(
			sin(theta) * cos(phi),
			cos(theta),
			sin(theta) * sin(phi)
		)
		# 随机旋转速率 0.1 ~ 0.5
		var rate := rng.randf_range(0.1, 0.5)
		plate_angular_vel.append(axis * rate)

		# 约 30% 大陆板块
		plate_crust_type.append(
			CrustType.CONTINENTAL if rng.randf() < 0.3 else CrustType.OCEANIC
		)

	# 填充每个格子的地壳类型
	for lat_idx in height:
		for lon_idx in width:
			var pid := plate_id[lat_idx][lon_idx]
			crust_type[lat_idx][lon_idx] = plate_crust_type[pid]


func get_neighbors(lat_idx: int, lon_idx: int) -> Array[Dictionary]:
	var neighbors: Array[Dictionary] = []
	var lon_left := (lon_idx - 1 + width) % width
	var lon_right := (lon_idx + 1) % width
	var lat_above := lat_idx - 1
	var lat_below := lat_idx + 1

	if lat_above >= 0:
		neighbors.append({"lat": lat_above, "lon": lon_idx})
	if lat_below < height:
		neighbors.append({"lat": lat_below, "lon": lon_idx})
	if not _is_pole(lat_idx):
		neighbors.append({"lat": lat_idx, "lon": lon_left})
		neighbors.append({"lat": lat_idx, "lon": lon_right})
	return neighbors


func _is_pole(lat_idx: int) -> bool:
	return lat_idx == 0 or lat_idx == height - 1


func compute_terrain(seed: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed + 2

	# 1. 基础噪声（微小地形起伏）
	for lat_idx in height:
		for lon_idx in width:
			elevation[lat_idx][lon_idx] = rng.randf_range(-0.5, 0.5)

	# 2. 边界地形计算
	for lat_idx in height:
		for lon_idx in width:
			var pos := grid_centers[lat_idx][lon_idx]
			var my_id := plate_id[lat_idx][lon_idx]
			var my_omega := plate_angular_vel[my_id]
			var my_crust := crust_type[lat_idx][lon_idx]

			var total_contrib := 0.0
			var n_count := 0

			for n in get_neighbors(lat_idx, lon_idx):
				var n_id := plate_id[n.lat][n.lon]
				if n_id == my_id:
					continue

				var n_pos := grid_centers[n.lat][n.lon]
				var n_crust := crust_type[n.lat][n.lon]

				# 表面速度 v = omega × p
				var my_vel := my_omega.cross(pos)
				var n_vel := plate_angular_vel[n_id].cross(n_pos)
				var rel_vel := my_vel - n_vel

				# 边界法线方向（从邻居指向当前格）
				var normal := (pos - n_pos).normalized()
				var convergence := rel_vel.dot(normal)

				var contrib := _calc_boundary_effect(convergence, my_crust, n_crust)
				total_contrib += contrib
				n_count += 1

			if n_count > 0:
				elevation[lat_idx][lon_idx] = total_contrib / float(n_count)


func _calc_boundary_effect(convergence: float, my_crust: CrustType, n_crust: CrustType) -> float:
	var threshold := 0.01
	var strength := abs(convergence) * 100.0

	if convergence > threshold:
		# 汇聚边界
		if my_crust == CrustType.CONTINENTAL and n_crust == CrustType.CONTINENTAL:
			return strength * 2.0     # 大陆-大陆碰撞 → 高山
		elif my_crust == CrustType.CONTINENTAL:
			return strength * 1.0     # 大陆俯冲海洋 → 火山弧
		elif n_crust == CrustType.CONTINENTAL:
			return -strength * 0.6    # 海洋俯冲大陆 → 海沟
		else:
			return strength * 0.4     # 海洋-海洋汇聚 → 岛弧
	elif convergence < -threshold:
		# 分离边界
		if my_crust == CrustType.CONTINENTAL:
			return -strength * 1.0    # 大陆裂谷
		else:
			return strength * 0.2     # 洋中脊
	else:
		return 0.0                    # 转换断层
