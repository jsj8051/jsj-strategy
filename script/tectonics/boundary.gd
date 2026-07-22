class_name Boundary
extends RefCounted

## 边界数据结构
## 每条边界描述两个相邻板块之间的交界，维护状态变量供 ODE 演化
## 阶段0：仅数据容器 + 接口预留；阶段3完整实现 ODE 与状态机

enum BoundaryType {
	RIFTING = 0,      # 裂谷
	SPREADING = 1,    # 扩张洋脊
	MATURE = 2,       # 成熟洋盆
	SUBDUCTING = 3,   # 俯冲中
	CLOSING = 4,      # 闭合中
	SUTURED = 5       # 缝合造山
}

var id: int = -1
var plate_a: int = -1              # 板块 A（id 较小者）
var plate_b: int = -1              # 板块 B（id 较大者）
var length: float = 0.0            # 边界长度（格子段数，后续换算 km）
var normal: Vector3 = Vector3.ZERO # 球面切向法向量（从 A 指向 B）
var midpoint: Vector3 = Vector3.ZERO # 边界中点（球面位置，已乘 radius）
var type: int = BoundaryType.RIFTING
var age: float = 0.0               # 边界年龄（Myr）
var stress: float = 0.0            # 累积应力（MPa）
var subducted_volume: float = 0.0  # 累积俯冲体积
var slab_length: float = 0.0       # 当前板片长度（km）

## 构成这条边界的格子段列表
## 每个元素 = Vector3i(lat, lon, direction)，direction: 0=右邻异板块, 1=下邻异板块
var segments: Array = []


func _init(p_id: int = -1, p_a: int = -1, p_b: int = -1) -> void:
	id = p_id
	plate_a = p_a
	plate_b = p_b


## 边界 ODE 更新（阶段3完整实现，此处留接口）
func update_ode(p_dt: float, p_v_normal: float) -> void:
	pass


## 边界状态转换检查（阶段3完整实现，此处留接口）
func check_transition(p_plates: Array) -> int:
	return type


## 获取边界类型名称（用于打印/调试）
static func type_name(p_type: int) -> String:
	match p_type:
		BoundaryType.RIFTING: return "RIFTING"
		BoundaryType.SPREADING: return "SPREADING"
		BoundaryType.MATURE: return "MATURE"
		BoundaryType.SUBDUCTING: return "SUBDUCTING"
		BoundaryType.CLOSING: return "CLOSING"
		BoundaryType.SUTURED: return "SUTURED"
		_: return "UNKNOWN"
