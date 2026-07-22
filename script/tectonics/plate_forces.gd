class_name PlateForces
extends RefCounted

## 板块受力计算（报告第三章 公式 2-5）
## 四种力：洋脊推力、板片拉力、地幔拖曳、碰撞阻力
## 单位约定：SI（m, kg, s, N, Pa, rad/s）
## 力矩单位：N·m

# ── 物理常量 ──────────────────────────────────────────
const RHO_MANTLE: float = 3300.0       # 地幔密度 kg/m³
const G: float = 9.81                   # 重力加速度 m/s²
const ALPHA: float = 3e-5               # 热膨胀系数 /K
const KAPPA: float = 1e-6               # 热扩散系数 m²/s
const ETA_ASTH: float = 1e21            # 软流圈粘度 Pa·s
const SIGMA_YIELD: float = 300e6        # 屈服强度 Pa
const DELTA_T_RIDGE: float = 1300.0     # 洋脊温度差 K
const H_ASTH: float = 1e5               # 软流圈厚度 m（100 km）
const OCEANIC_CRUST_H: float = 7000.0   # 海洋地壳厚度 m（7 km）
const SEC_PER_YR: float = 365.25 * 24.0 * 3600.0  # 1 yr = s

# ── 单位换算 ──────────────────────────────────────────
const KM_TO_M: float = 1000.0
const YR_TO_S: float = 365.25 * 24.0 * 3600.0

# 全局缩放：把物理 omega（rad/s）缩放到 rad/yr 量级（与旧版随机值 0.1-0.5 同量级）
# 实际地幔粘度极高，真实 omega 极小（~1e-16 rad/s = 3e-9 rad/yr）
# 这里用一个放大系数让模拟可见，相对关系仍由 K/F 决定
const OMEGA_SCALE: float = 1e16


## 公式 2：洋脊推力（速度无关）
## f_rp = ρ_m · g · α · ΔT · h² / 6
## 作用方向：沿 boundary.normal，从板块内推向板块外
## 对板块 A：力沿 -normal（推向 B）；对板块 B：力沿 +normal（推向 A）
## 返回：力向量（N）
static func ridge_push(p_b, p_plate, p_grid) -> Vector3:
	# 阶段1：边界状态机未实现，洋脊推力对所有非缝合边界生效
	# 后续阶段3 起仅 RIFTING/SPREADING/MATURE 类型生效
	if p_b.type == Boundary.BoundaryType.SUTURED:
		return Vector3.ZERO

	var h: float = OCEANIC_CRUST_H
	var f_per_m: float = RHO_MANTLE * G * ALPHA * DELTA_T_RIDGE * h * h / 6.0
	var length_m: float = _boundary_length_m(p_b, p_grid)
	var force_mag: float = f_per_m * length_m

	# A 推向 B（沿 -normal），B 推向 A（沿 +normal）
	var sign: float = -1.0 if p_plate.id == p_b.plate_a else 1.0
	return p_b.normal * force_mag * sign


## 公式 3：板片拉力（速度无关）
## f_sp = ρ_m · g · α · ΔT · slab_length · L / 2
## 仅当边界有俯冲板片时生效（slab_length > 0）
## 拉板块向俯冲方向
## 返回：力向量（N）
static func slab_pull(p_b, p_plate, p_grid) -> Vector3:
	if p_b.slab_length <= 0.0:
		return Vector3.ZERO
	if p_b.type != Boundary.BoundaryType.SUBDUCTING:
		return Vector3.ZERO

	var slab_m: float = p_b.slab_length * KM_TO_M
	var length_m: float = _boundary_length_m(p_b, p_grid)
	var force_mag: float = RHO_MANTLE * G * ALPHA * DELTA_T_RIDGE * slab_m * length_m / 2.0

	# 俯冲方（A）被拉向 B（+normal），仰冲方（B）被拉向 A（-normal）
	# 简化：假设 plate_a 总是俯冲方
	var sign: float = 1.0 if p_plate.id == p_b.plate_a else -1.0
	return p_b.normal * force_mag * sign


## 公式 4：地幔拖曳力矩（速度相关，唯一阻尼项）
## f_md = -η_asth · v / h_asth
## 力矩 τ_md = r × f_md ≈ -η_asth · R² / h_asth · ω
## 推导：r × (ω × r) = ω·|r|² - r·(r·ω)
## 在球面上 r = R·n，ω 切向（无径向分量），故 r·ω ≈ 0
## → τ_md ≈ -η_asth · R² / h_asth · ω
## 返回：阻尼系数（标量，作用于 3×3 单位矩阵），单位 N·m·s
static func mantle_drag_coeff(p_plate) -> float:
	var r_m: float = p_plate.centroid.length() * KM_TO_M
	return ETA_ASTH * r_m * r_m / H_ASTH


## 公式 5：碰撞阻力（速度相关，反对相对运动）
## f_cr = -σ_yield · L · sign(v_normal)
## v_normal = 两板块在边界中点的相对法向速度
## 返回：力向量（N）。注意：方向反对 v_normal
static func collision_resist(p_b, p_omega_a, p_omega_b, p_grid) -> Vector3:
	if p_b.type != Boundary.BoundaryType.CLOSING and p_b.type != Boundary.BoundaryType.SUBDUCTING:
		return Vector3.ZERO

	# 边界中点处的相对速度法向分量
	var mp: Vector3 = p_b.midpoint  # 球面位置（Godot 单位 = km）
	var v_a: Vector3 = p_omega_a.cross(mp)
	var v_b: Vector3 = p_omega_b.cross(mp)
	var v_rel: Vector3 = v_a - v_b
	var v_normal: float = v_rel.dot(p_b.normal)

	var length_m: float = _boundary_length_m(p_b, p_grid)
	var force_mag: float = SIGMA_YIELD * length_m

	# 反对 v_normal：v_normal > 0（汇聚）→ 力为 -normal；v_normal < 0（离散）→ 力为 +normal
	var s: float = 0.0
	if abs(v_normal) > 1e-15:
		s = -sign(v_normal)
	return p_b.normal * force_mag * s


## 内部：边界实际长度（米）
## 估算：每段约等于格子边长，按 cos(lat) 修正经度方向收缩
static func _boundary_length_m(p_b, p_grid) -> float:
	var h: int = p_grid.height
	var w: int = p_grid.width
	var R_m: float = p_grid.radius * KM_TO_M
	# 每格纬度跨度（弧度）
	var dlat: float = PI / float(h)
	# 每格经度跨度（赤道处，弧度）
	var dlon: float = TAU / float(w)
	# 估算单段长度：用边界中点处的格子尺寸
	var mid_lat_rad: float = asin(clamp(p_b.midpoint.normalized().y, -1.0, 1.0))
	var seg_len: float = R_m * sqrt(dlat * dlat + dlon * dlon * cos(mid_lat_rad) * cos(mid_lat_rad))
	return seg_len * float(p_b.segments.size())
