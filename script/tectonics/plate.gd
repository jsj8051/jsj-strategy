class_name Plate
extends RefCounted

## 板块数据结构
## 描述单个板块的完整状态（角速度、几何、地壳属性）
## 阶段0：数据容器；阶段1起 omega 由力矩平衡推导

var id: int = -1
var omega: Vector3 = Vector3.ZERO       # 角速度向量（rad/yr），方向=旋转轴，模长=速率
var centroid: Vector3 = Vector3.ZERO    # 球面质心（已乘 radius）
var area: float = 0.0                   # 面积（格子数，后续可换算 m²）
var age: float = 0.0                    # 平均地壳年龄（Myr）
var type: int = 0                       # 主要地壳类型（0=PRIMORDIAL, 1=OCEANIC, 2=CONTINENTAL）
var crust_thickness: float = 25.0       # 平均地壳厚度（km）
var density: float = 2.8                # 平均密度（g/cm³）
var boundary_ids: Array[int] = []       # 相邻边界 id 列表


func _init(p_id: int = -1) -> void:
	id = p_id


## 从 grid 重新计算质心
func compute_centroid_from_grid(p_grid) -> void:
	centroid = p_grid.plate_centroid(id)


## 合并另一个板块（阶段4完整实现，此处基础版）
func merge(p_other: Plate) -> void:
	var total: float = area + p_other.area
	if total > 0.0:
		crust_thickness = (crust_thickness * area + p_other.crust_thickness * p_other.area) / total
		density = (density * area + p_other.density * p_other.area) / total
		age = (age * area + p_other.age * p_other.area) / total
	area = total
	for bid in p_other.boundary_ids:
		if not boundary_ids.has(bid):
			boundary_ids.append(bid)


## 获取地壳类型名称
static func type_name(p_type: int) -> String:
	match p_type:
		0: return "PRIMORDIAL"
		1: return "OCEANIC"
		2: return "CONTINENTAL"
		_: return "UNKNOWN"
