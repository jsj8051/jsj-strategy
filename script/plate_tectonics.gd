class_name PlateTectonics
extends RefCounted

const _PlateGen = preload("res://script/plate_generator_recursive.gd")
const _Grid = preload("res://script/planet_grid.gd")

## ECS 风格格子数据容器
var grid: _Grid

## 板块级数据（按板块索引）
var plate_centers: Array          # [num_plates] Vector3
var plate_angular_vel: Array      # [num_plates] Vector3
var plate_crust_type: Array       # [num_plates] CrustType
var plate_weights: Array          # [num_plates] float
var num_plates: int


func initialize(p_radius: float, p_height: int, p_width: int, p_num_plates: int, p_seed: int = 0):
	grid = _Grid.new()
	grid.initialize(p_radius, p_height, p_width)

	num_plates = max(p_num_plates, 3)

	_generate_plates(p_seed)
	_assign_plate_properties(p_seed)
	_compute_terrain(p_seed)


# ── 板块生成 ──────────────────────────────────────────

func _generate_plates(seed: int):
	var gen = _PlateGen.new()
	var result: Dictionary = gen.generate(grid, num_plates, seed)
	num_plates = result["actual_count"]
	plate_centers = result["plate_centers"]
	plate_weights = result["plate_weights"]


# ── 属性赋值 ──────────────────────────────────────────

func _assign_plate_properties(seed: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed + 1

	plate_angular_vel = []
	plate_crust_type = []

	for i in num_plates:
		var theta: float = rng.randf() * PI
		var phi: float = rng.randf() * TAU
		var axis: Vector3 = Vector3(
			sin(theta) * cos(phi),
			cos(theta),
			sin(theta) * sin(phi)
		)
		var rate: float = rng.randf_range(0.1, 0.5)
		plate_angular_vel.append(axis * rate)

		plate_crust_type.append(
			_Grid.CrustType.CONTINENTAL if rng.randf() < 0.3 else _Grid.CrustType.OCEANIC
		)

	# 填充格子
	for lat in grid.height:
		for lon in grid.width:
			var pid: int = grid.get_plate(lat, lon)
			grid.set_crust(lat, lon, plate_crust_type[pid])


# ── 地形计算 ──────────────────────────────────────────

func _compute_terrain(seed: int):
	var rng = RandomNumberGenerator.new()
	rng.seed = seed + 2

	# 基础噪声
	for e in grid.elevations.size():
		grid.elevations[e] = rng.randf_range(-0.5, 0.5)

	# 边界地形
	for lat in grid.height:
		for lon in grid.width:
			var e: int = grid.entity(lat, lon)
			var pos: Vector3 = grid.positions[e]
			var my_id: int = grid.plates[e]
			var my_omega: Vector3 = plate_angular_vel[my_id]
			var my_crust: int = grid.crusts[e]

			var total_contrib: float = 0.0
			var n_count: int = 0

			for ne in grid.neighbors(lat, lon):
				var n_id: int = grid.plates[ne]
				if n_id == my_id:
					continue

				var n_pos: Vector3 = grid.positions[ne]
				var n_crust: int = grid.crusts[ne]

				var my_vel: Vector3 = my_omega.cross(pos)
				var n_vel: Vector3 = plate_angular_vel[n_id].cross(n_pos)
				var rel_vel: Vector3 = my_vel - n_vel

				var normal: Vector3 = (pos - n_pos).normalized()
				var convergence: float = rel_vel.dot(normal)

				total_contrib += _calc_boundary_effect(convergence, my_crust, n_crust)
				n_count += 1

			if n_count > 0:
				grid.elevations[e] += total_contrib / float(n_count)


func _calc_boundary_effect(convergence: float, my_crust: int, n_crust: int) -> float:
	var threshold: float = 0.01
	var strength: float = abs(convergence) * 100.0

	if convergence > threshold:
		if my_crust == _Grid.CrustType.CONTINENTAL and n_crust == _Grid.CrustType.CONTINENTAL:
			return strength * 2.0
		elif my_crust == _Grid.CrustType.CONTINENTAL:
			return strength * 1.0
		elif n_crust == _Grid.CrustType.CONTINENTAL:
			return -strength * 0.6
		else:
			return strength * 0.4
	elif convergence < -threshold:
		if my_crust == _Grid.CrustType.CONTINENTAL:
			return -strength * 1.0
		else:
			return strength * 0.2
	else:
		return 0.0
