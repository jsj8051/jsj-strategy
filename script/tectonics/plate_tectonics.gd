class_name PlateTectonics
extends RefCounted

const _PlateGen = preload("res://script/core/plate_generator_recursive.gd")
const _Grid = preload("res://script/core/planet_grid.gd")
const _Plate = preload("res://script/tectonics/plate.gd")
const _BoundaryGraph = preload("res://script/tectonics/boundary_graph.gd")
const _PlateForces = preload("res://script/tectonics/plate_forces.gd")
const _LinearSolver = preload("res://script/solver/linear_solver.gd")

## ECS 风格格子数据容器
var grid: _Grid

## 板块级数据（按板块索引，旧字段保留以兼容阶段1 之前的地形计算）
var plate_centers: Array          # [num_plates] Vector3
var plate_angular_vel: Array      # [num_plates] Vector3
var plate_density: Array          # [num_plates] float
var plate_weights: Array          # [num_plates] float
var num_plates: int

## 阶段0 新增：结构化板块与边界图
var plates: Array = []            # [num_plates] Plate 对象
var boundaries: _BoundaryGraph    # BoundaryGraph 实例

## 阶段2.5：地形计算用的 seed（initialize 时缓存，step 后重算地形复用）
var _terrain_seed: int = 0

## 阶段1：力矩平衡求解后归一化目标（rad/yr）
## 与旧版随机值同量级，便于地形计算沿用旧阈值
const TARGET_MAX_OMEGA: float = 0.3


func initialize(p_radius: float, p_height: int, p_width: int, p_num_plates: int, p_seed: int = 0):
	grid = _Grid.new()
	grid.initialize(p_radius, p_height, p_width)

	num_plates = max(p_num_plates, 3)
	_terrain_seed = p_seed

	_generate_plates(p_seed)
	_assign_plate_properties(p_seed)

	# 阶段0：构建结构化板块与边界图
	_build_plates_from_grid()
	_build_boundary_graph()

	# 阶段1：用力矩平衡求解 omega
	_solve_velocities()

	# 阶段2.5：用 Voronoi 重新分配格子，与 step() 用的算法一致
	# 否则初始画面（递归切割分配）与按→后画面（Voronoi 分配）不一致，会跳变
	_reassign_cells_to_plates()
	_rebuild_after_motion()  # 重建边界图 + 地形（会用新的格子归属）


## 阶段2.5：单步推进（质心旋转 + 格子重新分配模型）
## 1. 重新求解 omega（边界状态变化后力矩变化）
## 2. 自适应子步长（保证最快质心单步位移 ≤ dx）
## 3. 旋转每板块的"质心"（仅 12 次四元数旋转，非 64800 次）
## 4. 格子位置不动，按"最近质心"重新分配 grid.plates[e]
## 5. 重建边界图（基于新归属）
## p_dt 单位：年（yr）
## 好处：格子网格永远规则无缝，边界自然移动
func step(p_dt: float) -> void:
	_solve_velocities()

	var v_max: float = max_linear_velocity()
	var dx: float = _cell_arc_length()  # 单位：km（grid 单位）
	var step_dt: float = p_dt
	if v_max > 1e-9:
		step_dt = min(p_dt, dx * 0.5 / v_max)  # 0.5 安全系数

	_advance_plate_centroids(step_dt)
	_reassign_cells_to_plates()
	_rebuild_after_motion()


## 当前最大线速度（km/yr，grid 单位）
## v = |omega × r|，r 长度 = radius（km）
func max_linear_velocity() -> float:
	var v_max: float = 0.0
	for p in plates:
		if p == null:
			continue
		var v: float = abs(p.omega.length() * grid.radius)
		if v > v_max:
			v_max = v
	return v_max


## 单格弧长（km，grid 单位）
func _cell_arc_length() -> float:
	var dlat: float = PI / float(grid.height)
	return grid.radius * dlat


## 旋转每板块的质心（仅 12 次四元数旋转）
## grid.positions 不动，只有 plate.centroid 随 omega 旋转
func _advance_plate_centroids(p_dt: float) -> void:
	for i in num_plates:
		var plate: _Plate = plates[i]
		if plate == null:
			continue
		var omega: Vector3 = plate.omega
		var angle: float = omega.length() * p_dt  # 旋转角度（rad）
		if abs(angle) < 1e-12:
			continue
		var axis: Vector3 = omega.normalized()
		var q := Quaternion(axis, angle)
		var new_c: Vector3 = q * plate.centroid
		# 投影回球面
		var len: float = new_c.length()
		if len > 1e-9:
			new_c = new_c * (grid.radius / len)
		plate.centroid = new_c


## 重新分配格子到最近质心
## 遍历所有格子，找方向最接近的板块质心，更新 grid.plates[e]
## O(N·P)，N=64800，P=12，约 78 万次点积，可接受
func _reassign_cells_to_plates() -> void:
	# 预算每板块质心的单位方向
	var centroids: PackedVector3Array = PackedVector3Array()
	centroids.resize(num_plates)
	for i in num_plates:
		if plates[i] != null:
			centroids[i] = plates[i].centroid.normalized()
		else:
			centroids[i] = Vector3.UP

	var positions: PackedVector3Array = grid.positions
	for e in positions.size():
		var pos: Vector3 = positions[e].normalized()
		var best_pid: int = 0
		var best_dot: float = -2.0
		for i in num_plates:
			var d: float = pos.dot(centroids[i])
			if d > best_dot:
				best_dot = d
				best_pid = i
		grid.plates[e] = best_pid


## 旋转后重建：更新板块面积统计、边界图、地形
## 注意：质心已经由 _advance_plate_centroids 旋转更新，这里不再重算
func _rebuild_after_motion() -> void:
	# 重新统计每板块面积（格子数）
	for i in num_plates:
		if plates[i] != null:
			plates[i].area = 0.0
	for e in grid.plates.size():
		var pid: int = grid.plates[e]
		if pid >= 0 and pid < num_plates and plates[pid] != null:
			plates[pid].area += 1.0
	# 重建边界图
	_build_boundary_graph()
	# 重算地形（基于新归属 + 当前 omega）
	# 注意：_compute_terrain 用固定 seed 重置噪声，每步都重算会清掉演化
	# 阶段2.5 暂接受这个简化（地形不演化，只反映当前边界状态）
	_compute_terrain(_terrain_seed)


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
	plate_density = []

	for i in num_plates:
		# 阶段1：omega 不再随机赋值，由 _solve_velocities 求解
		plate_angular_vel.append(Vector3.ZERO)
		plate_density.append(rng.randf_range(2.7, 3.0))

	# 填充格子密度
	for lat in grid.height:
		for lon in grid.width:
			var pid: int = grid.get_plate(lat, lon)
			grid.set_density(lat, lon, plate_density[pid])


# ── 阶段1：力矩平衡求解速度 ───────────────────────────

## 组装 K·Ω = F 并求解 omega，回填到 plates[i].omega 和 plate_angular_vel[i]
## K: 3N×3N 刚度矩阵（对角=地幔拖曳阻尼，非对角=边界速度耦合，阶段1 仅对角）
## F: 3N 外力向量（ridge_push + slab_pull 力矩，阶段1 无 collision_resist）
## Ω: 3N 角速度向量（每板块 3 分量）
## 归一化：求解后把最大 |omega| 缩放到 TARGET_MAX_OMEGA，保留方向与相对大小
## 原因：物理 omega 数值极小（rad/s 量级 ~1e-16），且与 R/L 等几何量强耦合
## 阶段1 关心的是"力→速度"因果链的正确性（方向 + 相对大小），不是绝对数值
func _solve_velocities() -> void:
	var N: int = num_plates
	var size: int = 3 * N

	var K := PackedFloat64Array()
	K.resize(size * size)
	K.fill(0.0)

	var F := PackedFloat64Array()
	F.resize(size)
	F.fill(0.0)

	_assemble_stiffness(K, N)
	_assemble_forces(F, N)

	# 求解 K·Ω = F（K 正定，因对角为正的地幔拖曳阻尼）
	var omega_flat := _LinearSolver.solve_cholesky(K, F, size)

	# 求最大 |omega| 用于归一化
	var max_omega: float = 0.0
	for i in N:
		var ox: float = omega_flat[3 * i]
		var oy: float = omega_flat[3 * i + 1]
		var oz: float = omega_flat[3 * i + 2]
		var mag: float = sqrt(ox * ox + oy * oy + oz * oz)
		if mag > max_omega:
			max_omega = mag

	var scale: float = 1.0
	if max_omega > 1e-30:
		scale = TARGET_MAX_OMEGA / max_omega

	# 回填到 plates 和 plate_angular_vel
	for i in N:
		var omega: Vector3 = Vector3(
			omega_flat[3 * i] * scale,
			omega_flat[3 * i + 1] * scale,
			omega_flat[3 * i + 2] * scale
		)
		plates[i].omega = omega
		plate_angular_vel[i] = omega


## 组装刚度矩阵 K（3N×3N）
## 阶段1：仅对角块（地幔拖曳阻尼，每板块 3×3 标量矩阵 = coeff·I）
## 阶段3 起：非对角块加入碰撞阻力的速度耦合项
func _assemble_stiffness(p_K: PackedFloat64Array, p_N: int) -> void:
	var size: int = 3 * p_N
	for i in p_N:
		var plate: _Plate = plates[i]
		var drag_coeff: float = _PlateForces.mantle_drag_coeff(plate)
		# 对角块 3x3 = drag_coeff · I
		for k in 3:
			var idx: int = (3 * i + k) * size + (3 * i + k)
			p_K[idx] += drag_coeff


## 组装外力向量 F（3N）
## 每板块的外力力矩 = Σ_boundary (r × (f_rp + f_sp))
## 注意：r 单位是 km，力单位是 N，力矩单位 N·km；与 K 的单位 N·m·s 不一致
## 需要把 r 换算到 m：r_m = centroid * KM_TO_M
func _assemble_forces(p_F: PackedFloat64Array, p_N: int) -> void:
	for i in p_N:
		var plate: _Plate = plates[i]
		# centroid 在 Godot 单位（km），换算到 m
		var r_m: Vector3 = plate.centroid * _PlateForces.KM_TO_M
		var torque: Vector3 = Vector3.ZERO

		for bid in plate.boundary_ids:
			var b = boundaries.get_by_id(bid)
			if b == null:
				continue

			# 洋脊推力力矩（速度无关外力）
			var f_rp: Vector3 = _PlateForces.ridge_push(b, plate, grid)
			torque += r_m.cross(f_rp)

			# 板片拉力力矩（速度无关外力）
			var f_sp: Vector3 = _PlateForces.slab_pull(b, plate, grid)
			torque += r_m.cross(f_sp)

			# 碰撞阻力速度相关，阶段1 简化不引入（K 仅对角）
			# 阶段3 起会作为速度耦合项加入 K，常数项加入 F

		p_F[3 * i] = torque.x
		p_F[3 * i + 1] = torque.y
		p_F[3 * i + 2] = torque.z


# ── 阶段0：结构化板块构建 ────────────────────────────

## 从 grid 构造 Plate 对象列表，填充几何/物理属性
## 注意：omega 初始为 0，由 _solve_velocities() 通过力矩平衡求解后回填
func _build_plates_from_grid() -> void:
	plates.clear()
	plates.resize(num_plates)

	# 先按 grid 统计每板块的格子数（面积近似）
	var plate_cell_counts: PackedInt32Array = PackedInt32Array()
	plate_cell_counts.resize(num_plates)
	for e in grid.plates.size():
		var pid: int = grid.plates[e]
		if pid >= 0 and pid < num_plates:
			plate_cell_counts[pid] += 1

	for i in num_plates:
		var plate: _Plate = _Plate.new(i)
		plate.omega = plate_angular_vel[i]
		# plate_centroid 返回归一化向量（长度=1），需乘 radius 放到球面上
		plate.centroid = grid.plate_centroid(i) * grid.radius
		plate.area = float(plate_cell_counts[i])
		plate.density = plate_density[i]
		plate.crust_thickness = 25.0
		plate.age = 0.0
		plate.type = 0  # PRIMORDIAL（阶段5 才会按规则分化）
		plates[i] = plate


# ── 阶段0：边界图构建 ────────────────────────────────

## 构建边界图，并把 boundary_ids 回填到各 Plate
## 阶段2.5：传入 plates 数组，让边界法向量用旋转后的质心计算
func _build_boundary_graph() -> void:
	boundaries = _BoundaryGraph.new()
	boundaries.build_from_grid(grid, plates)

	# 回填 boundary_ids 到板块对象
	for i in num_plates:
		if i < plates.size() and plates[i] != null:
			plates[i].boundary_ids = boundaries.boundaries_of(i)


# ── 阶段0：验证摘要 ──────────────────────────────────

## 打印详细统计供用户验证阶段0/阶段1 产出
func print_validation_summary() -> void:
	print("══════════ 阶段1 验证摘要 ══════════")
	print("板块数: %d" % num_plates)
	print("边界数: %d" % boundaries.count())

	# 平均边界长度
	var total_len: float = 0.0
	var max_len: float = 0.0
	for b in boundaries.all():
		total_len += b.length
		if b.length > max_len:
			max_len = b.length
	var n_boundaries: int = boundaries.count()
	var avg_len: float = total_len / float(max(n_boundaries, 1))
	print("边界段总数: %.0f  平均长度: %.2f  最长: %.0f" % [total_len, avg_len, max_len])

	# 板块详情（含 omega 与受力）
	print("── 板块详情（omega 由力矩平衡推导） ──")
	print("  字段: omega=角速度向量(rad/yr)  |omega|=速率  drag=地幔拖曳阻尼  torque=外力力矩(N·m)")
	for i in num_plates:
		var p: _Plate = plates[i]
		var num_boundaries: int = p.boundary_ids.size()
		var neighbors: Array[int] = boundaries.neighbors_of(i)
		var drag_coeff: float = _PlateForces.mantle_drag_coeff(p)
		# 重新计算该板块外力力矩（供验证 omega 方向是否合理）
		var r_m: Vector3 = p.centroid * _PlateForces.KM_TO_M
		var torque: Vector3 = Vector3.ZERO
		for bid in p.boundary_ids:
			var b = boundaries.get_by_id(bid)
			if b == null:
				continue
			torque += r_m.cross(_PlateForces.ridge_push(b, p, grid))
			torque += r_m.cross(_PlateForces.slab_pull(b, p, grid))
		var omega: Vector3 = p.omega
		print("  Plate#%02d  area=%5.0f  bnd=%d  nbr=%d  | omega=(%.3f,%.3f,%.3f) |omega|=%.3f  drag=%s  torque=%s" %
			[i, p.area, num_boundaries, neighbors.size(),
			 omega.x, omega.y, omega.z, omega.length(),
			 _sci(drag_coeff), _sci3(torque)])

	# 边界详情（前 10 条示例）
	print("── 边界详情（前10条） ──")
	var shown: int = 0
	for b in boundaries.all():
		if shown >= 10:
			break
		print("  B#%02d  %d<->%d  len=%4.0f  type=%s  normal=(%.2f,%.2f,%.2f)" %
			[b.id, b.plate_a, b.plate_b, b.length,
			 Boundary.type_name(b.type),
			 b.normal.x, b.normal.y, b.normal.z])
		shown += 1

	print("══════════════════════════════════════")


## 打印深度诊断信息（用于排查质心/中点位置异常）
## 调用方式：tectonics.print_debug_detail()
## 性能：用 cartesian_to_lat_lon 做 O(1) 反查找格子；输出到文件避免污染 Output 面板
func print_debug_detail() -> void:
	var h: int = grid.height
	var w: int = grid.width
	var lines: PackedStringArray = PackedStringArray()
	lines.append("══════════ 阶段0 深度诊断 ══════════")

	# ── 板块质心诊断 ──
	lines.append("── 板块质心诊断 ──")
	lines.append("  closest_plate=质心方向落在哪个板块  ang=质心到该格子中心的角度(°)")
	for i in num_plates:
		var p: _Plate = plates[i]
		var c: Vector3 = p.centroid.normalized()
		# O(1) 反查：方向 -> lat/lon -> 格子索引
		var ll: Vector2 = PlanetMath.cartesian_to_lat_lon(c)
		var lat_idx: int = clamp(int((ll.x + 90.0) / 180.0 * h), 0, h - 1)
		var lon_idx: int = (int(ll.y / 360.0 * w) + w) % w
		var closest_e: int = grid.entity(lat_idx, lon_idx)
		var closest_plate: int = grid.plates[closest_e]
		var closest_pos: Vector3 = grid.positions[closest_e]
		var ang_to_plate: float = rad_to_deg(acos(clamp(c.dot(closest_pos.normalized()), -1.0, 1.0)))
		var lat_range: Vector2 = _plate_lat_lon_range(i)
		lines.append("  Plate#%02d area=%5.0f  centroid=(%.2f,%.2f,%.2f)  lat=[%.1f,%.1f]°  -> plate=%d  ang=%.2f°" %
			[i, p.area, c.x, c.y, c.z,
			 lat_range.x, lat_range.y,
			 closest_plate, ang_to_plate])

	# ── 边界中点诊断（前15条）──
	lines.append("── 边界中点诊断（前15条）──")
	lines.append("  closest_plate=中点方向落在哪个板块  on_boundary=中点是否落在该边界上")
	var shown_b: int = 0
	for b in boundaries.all():
		if shown_b >= 15:
			break
		var mp: Vector3 = b.midpoint.normalized()
		var ll2: Vector2 = PlanetMath.cartesian_to_lat_lon(mp)
		var lat_idx2: int = clamp(int((ll2.x + 90.0) / 180.0 * h), 0, h - 1)
		var lon_idx2: int = (int(ll2.y / 360.0 * w) + w) % w
		var closest_e2: int = grid.entity(lat_idx2, lon_idx2)
		var closest_plate2: int = grid.plates[closest_e2]
		# 检查该格子的四邻是否有 b.plate_a / b.plate_b 组合
		var mid_on_boundary: bool = false
		var cc: Vector2i = grid.coords(closest_e2)
		var my_p: int = grid.plates[closest_e2]
		var n0: int = grid.plates[grid.entity(cc.x, (cc.y + 1) % w)]
		var n1: int = grid.plates[grid.entity(cc.x, (cc.y - 1 + w) % w)]
		var n2: int = grid.plates[grid.entity(cc.x + 1, cc.y)] if cc.x + 1 < h else -1
		var n3: int = grid.plates[grid.entity(cc.x - 1, cc.y)] if cc.x > 0 else -1
		for np in [n0, n1, n2, n3]:
			if np >= 0 and np != my_p:
				var pair_a: int = min(my_p, np)
				var pair_b: int = max(my_p, np)
				if pair_a == min(b.plate_a, b.plate_b) and pair_b == max(b.plate_a, b.plate_b):
					mid_on_boundary = true
					break
		lines.append("  B#%02d %d<->%d mid=(%.2f,%.2f,%.2f)  seg=%d  -> plate=%d  on_boundary=%s" %
			[b.id, b.plate_a, b.plate_b,
			 mp.x, mp.y, mp.z,
			 b.segments.size(), closest_plate2,
			 "YES" if mid_on_boundary else "NO"])
		shown_b += 1

	lines.append("══════════════════════════════════════")

	# 写到用户目录下的文件，避免 Output 面板被海量文本拖累渲染
	var path: String = "user://debug_detail.txt"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		for line in lines:
			f.store_line(line)
		f.close()
	print("深度诊断已写入: %s（共 %d 行）" % [path, lines.size()])


## 内部：板块的纬度范围（度）
func _plate_lat_lon_range(p_pid: int) -> Vector2:
	var min_lat: float = 90.0
	var max_lat: float = -90.0
	for e in grid.plates.size():
		if grid.plates[e] == p_pid:
			var c: Vector2i = grid.coords(e)
			var lat_deg: float = -90.0 + (float(c.x) + 0.5) * (180.0 / float(grid.height))
			if lat_deg < min_lat: min_lat = lat_deg
			if lat_deg > max_lat: max_lat = lat_deg
	return Vector2(min_lat, max_lat)


## 内部：科学计数法字符串（GDScript % 不支持 %.2e）
func _sci(p_v: float) -> String:
	if abs(p_v) < 1e-30:
		return "0"
	var exp: int = int(log(abs(p_v)) / log(10.0))
	if exp < 0:
		exp = -((-exp + 2) / 3) * 3
	else:
		exp = (exp / 3) * 3
	var mantissa: float = p_v / pow(10.0, exp)
	return "%.2fe%d" % [mantissa, exp]


## 内部：Vector3 科学计数法字符串
func _sci3(p_v: Vector3) -> String:
	return "(%s,%s,%s)" % [_sci(p_v.x), _sci(p_v.y), _sci(p_v.z)]


# ── 地形计算（阶段0 保留旧实现，阶段5 替换） ─────────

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

			var total_contrib: float = 0.0
			var n_count: int = 0

			for ne in grid.neighbors(lat, lon):
				var n_id: int = grid.plates[ne]
				if n_id == my_id:
					continue

				var n_pos: Vector3 = grid.positions[ne]

				var my_vel: Vector3 = my_omega.cross(pos)
				var n_vel: Vector3 = plate_angular_vel[n_id].cross(n_pos)
				var rel_vel: Vector3 = my_vel - n_vel

				var normal: Vector3 = (pos - n_pos).normalized()
				var convergence: float = rel_vel.dot(normal)

				total_contrib += _calc_boundary_effect(convergence)
				n_count += 1

			if n_count > 0:
				grid.elevations[e] += total_contrib / float(n_count)


func _calc_boundary_effect(convergence: float) -> float:
	var threshold: float = 0.01
	var strength: float = abs(convergence) * 100.0

	if convergence > threshold:
		return strength * 1.0    # 汇聚 → 均匀抬升
	elif convergence < -threshold:
		return -strength * 0.5   # 离散 → 裂谷
	else:
		return 0.0               # 转换 → 不变
