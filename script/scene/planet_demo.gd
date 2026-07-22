extends Node3D

@export var radius: float = 30.0
@export var height_res: int = 180
@export var width_res: int = 360
@export var num_plates: int = 12
@export var random_seed: int = 42

## 初始可视化开关（运行时可用数字键切换，见 _unhandled_input）
@export var show_plate_boundaries: bool = true       # 2 键切换
@export var show_plate_centroids: bool = true        # 3 键切换
@export var show_boundary_normals: bool = true       # 4 键切换
@export var show_boundary_midpoints: bool = true     # 5 键切换
@export var color_mode: int = 0                      # 1 键循环: 0=plate 1=elevation 2=crust_type 3=age

## 阶段2：模拟模式
## 0 = 单次生成（旧版，不调用 step）
## 1 = 离线批跑（_ready 一次性跑 total_time/dt 步，再构建 mesh）
## 2 = 实时观察（_process 每帧跑 steps_per_frame 步，刷新 mesh）
@export var simulate_mode: int = 2
@export var total_time: float = 5.0e6        # 离线批跑总时长（年），5 Myr
@export var dt: float = 5.0e3                # 单步时长（年），5 kyr
@export var steps_per_frame: int = 1         # 实时模式每帧步数

const _Tectonics = preload("res://script/tectonics/plate_tectonics.gd")
const _Plate = preload("res://script/tectonics/plate.gd")

## 6 态边界配色（RIFTING/SPREADING/MATURE/SUBDUCTING/CLOSING/SUTURED）
const BOUNDARY_COLORS: Array[Color] = [
	Color(1.0, 0.3, 0.3),  # RIFTING    红
	Color(1.0, 0.6, 0.2),  # SPREADING  橙
	Color(0.3, 0.7, 1.0),  # MATURE     蓝
	Color(0.5, 0.2, 0.8),  # SUBDUCTING 紫
	Color(0.9, 0.9, 0.2),  # CLOSING    黄
	Color(0.9, 0.9, 0.9),  # SUTURED    白
]

var tectonics: _Tectonics

## 可视化图层节点引用（用于运行时切换可见性）
var _terrain_mesh_inst: MeshInstance3D
var _boundary_layer: MeshInstance3D
var _centroid_layer: MeshInstance3D
var _normal_layer: MeshInstance3D
var _midpoint_layer: MeshInstance3D

## 板块调色板（缓存供多个图层共用）
var _plate_colors: Array[Color] = []

## 阶段2：模拟运行时状态
var _sim_running: bool = false       # 启动时默认暂停
var _sim_time: float = 0.0          # 累计模拟时间（年）
var _sim_step_count: int = 0        # 累计步数


func _ready():
	tectonics = _Tectonics.new()
	tectonics.initialize(radius, height_res, width_res, num_plates, random_seed)

	# 预生成板块调色板（黄金角分布色相，保证视觉可分）
	_plate_colors.resize(tectonics.num_plates)
	for i in tectonics.num_plates:
		var hue: float = fmod(i * 0.618033988749895, 1.0)
		_plate_colors[i] = Color.from_hsv(hue, 0.8, 0.95)

	# 阶段2：模式分支
	if simulate_mode == 1:
		# 离线批跑：先跑完所有步，再构建 mesh
		_run_offline_batch()
		_build_visuals()
		_print_ready_info("离线批跑完成")
	else:
		# 模式 0（单次生成）和 2（实时观察）都先构建初始可视化
		_build_visuals()
		if simulate_mode == 2:
			# 启动默认暂停，按空格继续，按→单步前进
			_sim_running = false
			_print_ready_info("实时观察模式（已暂停）")
		else:
			_print_ready_info("单次生成模式")


## 离线批跑：跑 total_time/dt 步，每 100 步打印进度
func _run_offline_batch() -> void:
	var total_steps: int = int(total_time / dt)
	print("── 离线批跑开始 ──")
	print("  总时长: %.2e yr  步长: %.2e yr  总步数: %d" % [total_time, dt, total_steps])
	for i in total_steps:
		tectonics.step(dt)
		_sim_time += dt
		_sim_step_count += 1
		if _sim_step_count % 100 == 0:
			print("  step=%d  time=%.2e yr  v_max=%.3e km/yr  plates=%d" %
				[_sim_step_count, _sim_time, tectonics.max_linear_velocity(), tectonics.num_plates])
	print("── 离线批跑完成 ──")


## 构建所有可视化图层（地形 + 边界 + 质心 + 法向量 + 中点）
func _build_visuals() -> void:
	_terrain_mesh_inst = MeshInstance3D.new()
	_terrain_mesh_inst.mesh = _build_terrain_mesh()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	_terrain_mesh_inst.material_override = mat
	add_child(_terrain_mesh_inst)

	_rebuild_boundary_layer()
	_rebuild_centroid_layer()
	_rebuild_normal_layer()
	_rebuild_midpoint_layer()


## 实时模式：每帧推进 steps_per_frame 步并刷新可视化
func _process(_delta: float) -> void:
	if not _sim_running or simulate_mode != 2:
		return

	for i in steps_per_frame:
		tectonics.step(dt)
		_sim_time += dt
		_sim_step_count += 1

	# 刷新可视化（每帧重建 mesh + 图层）
	_refresh_visuals()


## 重建所有可视化（用于实时模式每帧刷新）
## 性能：地形 mesh 64800 格 × 6 顶点 ≈ 39 万顶点，每帧重建代价较高
## 优化：可改为 LOD/降采样，但阶段2 优先功能正确性
func _refresh_visuals() -> void:
	_terrain_mesh_inst.mesh = _build_terrain_mesh()
	_rebuild_boundary_layer()
	_rebuild_centroid_layer()
	_rebuild_normal_layer()
	_rebuild_midpoint_layer()


func _print_ready_info(p_mode_name: String) -> void:
	print("── %s ──" % p_mode_name)
	print("板块数: ", tectonics.num_plates)
	print("格子分辨率: %d × %d (共 %d 格)" %
		[tectonics.grid.height, tectonics.grid.width,
		 tectonics.grid.height * tectonics.grid.width])
	print("──────────────────")
	tectonics.print_validation_summary()
	# tectonics.print_debug_detail()  # 输出到文件，避免污染 Output
	print("")
	print("── 运行时按键 ──")
	print("  1 = 切换着色模式 (plate/elevation/crust_type/age)")
	print("  2 = 切换边界线")
	print("  3 = 切换板块质心")
	print("  4 = 切换边界法向量")
	print("  5 = 切换边界中点")
	print("  空格 = 暂停/继续实时模拟")
	print("  → (右方向键) = 单步前进（暂停状态下推进 1 步）")
	print("  R = 重置（重新生成初始板块）")
	print("  P = 重新打印验证摘要")
	print("  D = 重新打印深度诊断")
	print("──────────────────")


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var ke: InputEventKey = event
	if ke.echo:
		return
	match ke.keycode:
		KEY_1:
			color_mode = (color_mode + 1) % 4
			_terrain_mesh_inst.mesh = _build_terrain_mesh()
			print("着色模式 -> %s" % _color_mode_name(color_mode))
		KEY_2:
			show_plate_boundaries = not show_plate_boundaries
			_boundary_layer.visible = show_plate_boundaries
			print("边界线: %s" % show_plate_boundaries)
		KEY_3:
			show_plate_centroids = not show_plate_centroids
			_centroid_layer.visible = show_plate_centroids
			print("板块质心: %s" % show_plate_centroids)
		KEY_4:
			show_boundary_normals = not show_boundary_normals
			_normal_layer.visible = show_boundary_normals
			print("边界法向量: %s" % show_boundary_normals)
		KEY_5:
			show_boundary_midpoints = not show_boundary_midpoints
			_midpoint_layer.visible = show_boundary_midpoints
			print("边界中点: %s" % show_boundary_midpoints)
		KEY_SPACE:
			if simulate_mode == 2:
				_sim_running = not _sim_running
				print("模拟: %s  (step=%d  time=%.2e yr)" %
					["运行中" if _sim_running else "已暂停", _sim_step_count, _sim_time])
		KEY_RIGHT:
			if simulate_mode == 2:
				# 单步前进：暂停状态下推进 1 步并刷新
				tectonics.step(dt)
				_sim_time += dt
				_sim_step_count += 1
				_refresh_visuals()
				print("单步 -> step=%d  time=%.2e yr  v_max=%.3e km/yr" %
					[_sim_step_count, _sim_time, tectonics.max_linear_velocity()])
		KEY_R:
			if simulate_mode == 2:
				_sim_running = false
				_sim_time = 0.0
				_sim_step_count = 0
				tectonics = _Tectonics.new()
				tectonics.initialize(radius, height_res, width_res, num_plates, random_seed)
				_refresh_visuals()
				print("已重置（重新生成初始板块）")
		KEY_P:
			tectonics.print_validation_summary()
		KEY_D:
			tectonics.print_debug_detail()


func _color_mode_name(p_mode: int) -> String:
	match p_mode:
		0: return "按板块编号"
		1: return "按地形高度"
		2: return "按地壳类型"
		3: return "按地壳年龄"
		_: return "未知"


## 为 ImmediateMesh 图层生成无光照材质，让 surface_set_color 的顶点颜色直接显示
## 否则默认材质 vertex_color_use_as_albedo=false，所有颜色都会变灰
func _make_overlay_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = false  # 保留深度测试，让背面的图层被地形遮挡
	return mat


# ── 主地形网格 ────────────────────────────────────────

func _build_terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var g = tectonics.grid
	var h: int = g.height
	var w: int = g.width

	# 预计算高度归一化范围（用于 elevation 着色）
	var elev_min: float = INF
	var elev_max: float = -INF
	if color_mode == 1:
		for v in g.elevations:
			if v < elev_min: elev_min = v
			if v > elev_max: elev_max = v
	var elev_range: float = max(elev_max - elev_min, 0.001)

	# 预计算年龄范围（用于 age 着色，阶段0 全为 0，但保留接口）
	var age_min: float = INF
	var age_max: float = -INF
	if color_mode == 3:
		for v in g.ages:
			if v < age_min: age_min = v
			if v > age_max: age_max = v
	var age_range: float = max(age_max - age_min, 0.001)

	for lat in h:
		for lon in w:
			var e: int = g.entity(lat, lon)
			var color: Color = _calc_cell_color(e, g, elev_min, elev_range, age_min, age_range)

			# 阶段2：mesh 顶点改用 grid.positions（格子中心位置，会随板块旋转更新）
			# 之前用 lat_lon_to_cartesian(lat,lon) 按格子索引算位置，旋转后 mesh 不变
			# 现在用格子 4 角 = 4 个相邻格子中心的 position 平均，保证：
			#   1. 漂移时 mesh 跟着动（positions 被旋转更新）
			#   2. 相邻格子共享角点，无裂缝
			# 角点约定（lat 从北极向南极递增，lon 从本初子午线向东递增）：
			#   v0 = 左上角 = (lat-1, lon-1) 与 (lat, lon) 的对角中点
			#   v1 = 右上角 = (lat-1, lon)   与 (lat, lon+1) 的对角中点
			#   v2 = 左下角 = (lat, lon-1)   与 (lat+1, lon) 的对角中点
			#   v3 = 右下角 = (lat, lon)     与 (lat+1, lon+1) 的对角中点
			# 简化：直接用 4 个相邻格子中心 position 的归一化平均 × radius
			var lat_n: int = max(lat - 1, 0)
			var lat_s: int = min(lat + 1, h - 1)
			var lon_w: int = (lon - 1 + w) % w
			var lon_e: int = (lon + 1) % w

			var p_nw: Vector3 = g.positions[g.entity(lat_n, lon_w)].normalized()
			var p_ne: Vector3 = g.positions[g.entity(lat_n, lon_e)].normalized()
			var p_sw: Vector3 = g.positions[g.entity(lat_s, lon_w)].normalized()
			var p_se: Vector3 = g.positions[g.entity(lat_s, lon_e)].normalized()
			var p_c: Vector3 = g.positions[e].normalized()

			# 4 角 = 相邻格子中心方向与当前格子中心方向的平均，再归一化乘 radius
			# 这样角点自然落在相邻格子之间，且随 positions 旋转
			var v0: Vector3 = (p_nw + p_c).normalized() * g.radius
			var v1: Vector3 = (p_ne + p_c).normalized() * g.radius
			var v2: Vector3 = (p_sw + p_c).normalized() * g.radius
			var v3: Vector3 = (p_se + p_c).normalized() * g.radius

			var n0: Vector3 = v0.normalized()
			var n1: Vector3 = v1.normalized()
			var n2: Vector3 = v2.normalized()
			var n3: Vector3 = v3.normalized()

			# 三角形顶点顺序：CCW 朝外（lat_lon 系 y 朝上）
			st.set_normal(n0); st.set_color(color); st.add_vertex(v0)
			st.set_normal(n1); st.set_color(color); st.add_vertex(v1)
			st.set_normal(n2); st.set_color(color); st.add_vertex(v2)

			st.set_normal(n1); st.set_color(color); st.add_vertex(v1)
			st.set_normal(n3); st.set_color(color); st.add_vertex(v3)
			st.set_normal(n2); st.set_color(color); st.add_vertex(v2)

	# 注意：不用 st.index() —— 实测索引化反而引起卡顿
	# 旧版（HEAD）直接 commit() 无卡顿，保持一致
	return st.commit()


## 计算单格颜色（根据 color_mode）
func _calc_cell_color(e: int, g, p_elev_min: float, p_elev_range: float,
					  p_age_min: float, p_age_range: float) -> Color:
	match color_mode:
		0:  # plate
			return _plate_colors[g.plates[e]]
		1:  # elevation
			var t: float = (g.elevations[e] - p_elev_min) / p_elev_range
			return _elevation_color(t)
		2:  # crust_type
			return _crust_type_color(g.crusts[e])
		3:  # age
			var ta: float = (g.ages[e] - p_age_min) / p_age_range
			return _age_color(ta)
		_:
			return Color.WHITE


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


## 地壳类型色板：PRIMORDIAL 灰 / OCEANIC 蓝 / CONTINENTAL 绿
func _crust_type_color(p_type: int) -> Color:
	match p_type:
		0: return Color(0.5, 0.5, 0.5)   # PRIMORDIAL 灰
		1: return Color(0.2, 0.4, 0.8)   # OCEANIC 蓝
		2: return Color(0.3, 0.7, 0.3)   # CONTINENTAL 绿
		_: return Color.MAGENTA


## 年龄热力图：0=深蓝 → 1=深红
func _age_color(t: float) -> Color:
	return Color(0.1, 0.2, 0.6).lerp(Color(0.8, 0.2, 0.1), clamp(t, 0.0, 1.0))


# ── 边界图层（按 6 态着色） ──────────────────────────

func _rebuild_boundary_layer() -> void:
	if _boundary_layer != null:
		_boundary_layer.queue_free()
	var im := ImmediateMesh.new()
	_boundary_layer = MeshInstance3D.new()
	_boundary_layer.mesh = im
	_boundary_layer.name = "BoundaryLayer"

	# 每条边界按其 type 着色（阶段0 全为 RIFTING）
	var g = tectonics.grid
	var h: int = g.height
	var w: int = g.width

	# 由于 ImmediateMesh 一次 surface 只能用一种颜色，
	# 按 6 种类型分 6 个 surface，每个 surface 内画对应类型的所有边界段
	var by_type: Array[Array] = []
	by_type.resize(6)
	for i in 6:
		by_type[i] = []

	for lat in h:
		for lon in w:
			var e: int = g.entity(lat, lon)
			var my_id: int = g.plates[e]

			var right_lon := (lon + 1) % w
			if g.get_plate(lat, right_lon) != my_id:
				# 右邻异板块：共享经度边（南北走向），段坐标 = (lat, lon, true=vertical)
				# 与 BoundaryGraph 的 Vector3i(lat, lon, 0) 一致（dir=0 = 横向段 = 经线边）
				# 但本函数用 is_vertical=true 表示"画经线段"，与 dir 含义不同
				var btype: int = _lookup_boundary_type(my_id, g.get_plate(lat, right_lon))
				by_type[btype].append([lat, lon, true])

			if lat + 1 < h and g.get_plate(lat + 1, lon) != my_id:
				# 下邻异板块：共享纬度边（东西走向），段坐标 = (lat, lon, false=horizontal)
				# 与 BoundaryGraph 的 Vector3i(lat, lon, 1) 一致（dir=1 = 纵向段 = 纬线边）
				var btype2: int = _lookup_boundary_type(my_id, g.get_plate(lat + 1, lon))
				by_type[btype2].append([lat, lon, false])

	# 6 个 surface 分别画
	for type_idx in 6:
		var segments: Array = by_type[type_idx]
		if segments.is_empty():
			continue
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_set_color(BOUNDARY_COLORS[type_idx])
		for seg in segments:
			var lat: int = seg[0]
			var lon: int = seg[1]
			var is_vertical: bool = seg[2]
			# 阶段2：边界段顶点改用 grid.positions（会随板块旋转更新）
			# is_vertical=true（右邻异板块）：画经线段
			#   两端 = (lat,lon) 与 (lat,lon+1) 格子中心 position 的角点
			# is_vertical=false（下邻异板块）：画纬线段
			#   两端 = (lat,lon) 与 (lat+1,lon) 格子中心 position 的角点
			# 角点 = 两个相邻格子中心方向的平均 × radius
			if is_vertical:
				var p_top: Vector3 = g.positions[g.entity(lat, lon)].normalized()
				var p_top_r: Vector3 = g.positions[g.entity(lat, (lon + 1) % w)].normalized()
				var p_bot: Vector3 = g.positions[g.entity(min(lat + 1, h - 1), lon)].normalized()
				var p_bot_r: Vector3 = g.positions[g.entity(min(lat + 1, h - 1), (lon + 1) % w)].normalized()
				# 上端 = (p_top + p_top_r) 中点
				var v_top: Vector3 = (p_top + p_top_r).normalized() * g.radius
				# 下端 = (p_bot + p_bot_r) 中点
				var v_bot: Vector3 = (p_bot + p_bot_r).normalized() * g.radius
				im.surface_add_vertex(v_top)
				im.surface_add_vertex(v_bot)
			else:
				var p_left: Vector3 = g.positions[g.entity(lat, lon)].normalized()
				var p_left_s: Vector3 = g.positions[g.entity(min(lat + 1, h - 1), lon)].normalized()
				var p_right: Vector3 = g.positions[g.entity(lat, (lon + 1) % w)].normalized()
				var p_right_s: Vector3 = g.positions[g.entity(min(lat + 1, h - 1), (lon + 1) % w)].normalized()
				# 左端 = (p_left + p_left_s) 中点
				var v_left: Vector3 = (p_left + p_left_s).normalized() * g.radius
				# 右端 = (p_right + p_right_s) 中点
				var v_right: Vector3 = (p_right + p_right_s).normalized() * g.radius
				im.surface_add_vertex(v_left)
				im.surface_add_vertex(v_right)
		im.surface_end()

	# 与原版 _draw_boundaries 一致：直接画在 g.radius 球面上，无缩放
	_boundary_layer.material_override = _make_overlay_material()
	add_child(_boundary_layer)


## 查找两个板块间边界的类型（不存在则返回 0=RIFTING）
func _lookup_boundary_type(p_a: int, p_b: int) -> int:
	var b = tectonics.boundaries.get_boundary(p_a, p_b)
	if b == null:
		return 0
	return b.type


# ── 板块质心图层（小球 + 编号） ──────────────────────

func _rebuild_centroid_layer() -> void:
	if _centroid_layer != null:
		_centroid_layer.queue_free()
	_centroid_layer = MeshInstance3D.new()
	_centroid_layer.name = "CentroidLayer"

	var im := ImmediateMesh.new()
	_centroid_layer.mesh = im

	# 每个板块一个十字标记 + 圆环，颜色 = 板块色
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in tectonics.num_plates:
		var plate: _Plate = tectonics.plates[i]
		var c: Vector3 = plate.centroid
		if c.length() < 1e-6:
			continue
		var normal: Vector3 = c.normalized()
		# 沿球面径向外推一点点避免被网格遮挡
		var center: Vector3 = c + normal * 0.02

		# 构造切平面两个正交基
		var up: Vector3 = Vector3.UP if abs(normal.y) < 0.99 else Vector3.RIGHT
		var tangent1: Vector3 = normal.cross(up).normalized()
		var tangent2: Vector3 = normal.cross(tangent1).normalized()

		var size: float = 1.2
		var color: Color = _plate_colors[i]

		im.surface_set_color(color)
		# 十字
		im.surface_add_vertex(center + tangent1 * size)
		im.surface_add_vertex(center - tangent1 * size)
		im.surface_add_vertex(center + tangent2 * size)
		im.surface_add_vertex(center - tangent2 * size)
		# 圆环（八边形近似）
		var ring_size: float = size * 0.7
		var prev: Vector3 = center + tangent1 * ring_size
		for k in 8:
			var ang: float = (k + 1) * TAU / 8.0
			var cur: Vector3 = center + (tangent1 * cos(ang) + tangent2 * sin(ang)) * ring_size
			im.surface_add_vertex(prev)
			im.surface_add_vertex(cur)
			prev = cur
	im.surface_end()

	_centroid_layer.material_override = _make_overlay_material()
	add_child(_centroid_layer)


# ── 边界法向量图层（沿球面大圆弧画的箭头） ───────────

func _rebuild_normal_layer() -> void:
	if _normal_layer != null:
		_normal_layer.queue_free()
	_normal_layer = MeshInstance3D.new()
	_normal_layer.name = "NormalLayer"

	var im := ImmediateMesh.new()
	_normal_layer.mesh = im

	# 沿球面大圆弧画三色渐变箭头：
	#   起点小段 绿色 = 板块 A 当前位置侧
	#   主体    黄色 = 运动路径
	#   终点 V 形 红色 = 运动方向（omega_a × midpoint 的切向投影）
	# 箭头方向 = 板块 A 在边界中点处的线速度方向（omega × r）
	var g = tectonics.grid
	var R: float = g.radius
	var R_eff: float = R + 0.05              # 略微外推避免 Z-fighting
	var arrow_arc: float = R * 0.10          # 箭头弧长（约 0.10 弧度 ≈ 5.7°）
	var N_seg: int = 12                      # 折线段数
	var head_size: float = arrow_arc * 0.35  # V 形头部大小
	var tail_frac: float = 0.20              # 起点绿色段占箭头总长比例
	var tip_frac: float = 0.30               # 终点红色段（含 V 形）占箭头总长比例

	# 三个 surface 分别画三色段（ImmediateMesh 一个 surface 只能一种颜色）
	# 先收集所有箭头的三类线段，再批量画
	var green_segs: Array = []  # 起点段
	var yellow_segs: Array = [] # 中间段
	var red_segs: Array = []    # 终点段 + V 形

	for b in tectonics.boundaries.all():
		var mp: Vector3 = b.midpoint
		if mp.length() < 1e-6:
			continue

		# 起点 P0 在 R_eff 球面上
		var radial0: Vector3 = mp.normalized()
		var P0: Vector3 = radial0 * R_eff

		# 板块 A 在中点处的线速度方向：v = omega_a × mp
		# 投影到中点切平面（减去径向分量）得到球面切向 T
		var plate_a: _Plate = tectonics.plates[b.plate_a]
		if plate_a == null:
			continue
		var v_a: Vector3 = plate_a.omega.cross(mp)
		# 投影到中点切平面
		var T: Vector3 = v_a - radial0 * v_a.dot(radial0)
		if T.length() < 1e-6:
			continue
		T = T.normalized()

		# 沿大圆弧采样 N_seg+1 个点：P(s) = P0·cos(s/R) + T·R·sin(s/R)
		var pts: PackedVector3Array = PackedVector3Array()
		pts.resize(N_seg + 1)
		for i in range(N_seg + 1):
			var s: float = arrow_arc * i / N_seg
			var cos_s: float = cos(s / R_eff)
			var sin_s: float = sin(s / R_eff)
			pts[i] = P0 * cos_s + T * R_eff * sin_s

		# 分段：[0, tail_frac] 绿，[tail_frac, 1-tip_frac] 黄，[1-tip_frac, 1] 红
		var tail_idx: int = int(N_seg * tail_frac)
		var tip_idx: int = int(N_seg * (1.0 - tip_frac))

		# 起点绿色段
		for i in range(0, tail_idx):
			green_segs.append([pts[i], pts[i + 1]])
		# 中间黄色段
		for i in range(tail_idx, tip_idx):
			yellow_segs.append([pts[i], pts[i + 1]])
		# 终点红色段
		for i in range(tip_idx, N_seg):
			red_segs.append([pts[i], pts[i + 1]])

		# 终点 V 形头部（红色）
		var s_end: float = arrow_arc
		var end_cos: float = cos(s_end / R_eff)
		var end_sin: float = sin(s_end / R_eff)
		var end_tangent: Vector3 = (-radial0 * end_sin + T * end_cos).normalized()
		var end_radial: Vector3 = (radial0 * end_cos + T * end_sin).normalized()
		var perp: Vector3 = end_radial.cross(end_tangent).normalized()
		var tip: Vector3 = pts[N_seg]
		var head_back_raw: Vector3 = tip - end_tangent * head_size
		var head_back: Vector3 = head_back_raw.normalized() * R_eff
		var perp_offset: Vector3 = perp * head_size * 0.5
		red_segs.append([tip, head_back + perp_offset])
		red_segs.append([tip, head_back - perp_offset])

	# 批量绘制三色段
	if not green_segs.is_empty():
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_set_color(Color(0.2, 1.0, 0.2))  # 绿色 = A 侧
		for seg in green_segs:
			im.surface_add_vertex(seg[0])
			im.surface_add_vertex(seg[1])
		im.surface_end()

	if not yellow_segs.is_empty():
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_set_color(Color(1.0, 1.0, 0.0))  # 黄色 = 路径
		for seg in yellow_segs:
			im.surface_add_vertex(seg[0])
			im.surface_add_vertex(seg[1])
		im.surface_end()

	if not red_segs.is_empty():
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		im.surface_set_color(Color(1.0, 0.2, 0.2))  # 红色 = 指向 B
		for seg in red_segs:
			im.surface_add_vertex(seg[0])
			im.surface_add_vertex(seg[1])
		im.surface_end()

	_normal_layer.material_override = _make_overlay_material()
	add_child(_normal_layer)


# ── 边界中点图层（小点标记） ─────────────────────────

func _rebuild_midpoint_layer() -> void:
	if _midpoint_layer != null:
		_midpoint_layer.queue_free()
	_midpoint_layer = MeshInstance3D.new()
	_midpoint_layer.name = "MidpointLayer"

	var im := ImmediateMesh.new()
	_midpoint_layer.mesh = im

	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_set_color(Color(0.0, 1.0, 1.0))  # 青色

	var dot_size: float = 0.5
	for b in tectonics.boundaries.all():
		var c: Vector3 = b.midpoint
		if c.length() < 1e-6:
			continue
		var normal: Vector3 = c.normalized()
		var center: Vector3 = c + normal * 0.03

		var up: Vector3 = Vector3.UP if abs(normal.y) < 0.99 else Vector3.RIGHT
		var t1: Vector3 = normal.cross(up).normalized()
		var t2: Vector3 = normal.cross(t1).normalized()

		# 画一个小方块标记
		im.surface_add_vertex(center + t1 * dot_size + t2 * dot_size)
		im.surface_add_vertex(center + t1 * dot_size - t2 * dot_size)
		im.surface_add_vertex(center + t1 * dot_size - t2 * dot_size)
		im.surface_add_vertex(center - t1 * dot_size - t2 * dot_size)
		im.surface_add_vertex(center - t1 * dot_size - t2 * dot_size)
		im.surface_add_vertex(center - t1 * dot_size + t2 * dot_size)
		im.surface_add_vertex(center - t1 * dot_size + t2 * dot_size)
		im.surface_add_vertex(center + t1 * dot_size + t2 * dot_size)
	im.surface_end()

	_midpoint_layer.material_override = _make_overlay_material()
	add_child(_midpoint_layer)


# ── 工具 ──────────────────────────────────────────────

func _get_elevation_range() -> String:
	var g = tectonics.grid
	var min_val := INF
	var max_val := -INF
	for v in g.elevations:
		if v < min_val: min_val = v
		if v > max_val: max_val = v
	return "%.3f ~ %.3f" % [min_val, max_val]
