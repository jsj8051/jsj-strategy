# 原始地壳系统设计

## 概述

将现有的硬编码大陆/大洋地壳类型分配改为统一的原始地壳初始化，同时引入地壳厚度属性作为格子级数据，为将来模拟驱动的物质分异做准备。

## 改动范围

只涉及**初始化阶段**，不添加模拟循环、不改变可视化。当前 `planet_demo.gd` 的渲染逻辑不受影响。

## 文件改动

### 1. `planet_grid.gd` — 数据层

**CrustType 枚举**：
```gdscript
enum CrustType { PRIMORDIAL = 0 }
```
删除 `OCEANIC` 和 `CONTINENTAL`，只保留一个原始类型。后续分化出的类型（`OCEANIC`, `CONTINENTAL`, `VOLCANIC` 等）将在未来模拟阶段添加。

**新增属性**：
```gdscript
var crust_thickness: PackedFloat32Array
```
每个格子的地壳厚度（单位：km）。在 `initialize()` 中分配 `height * width` 大小，所有格子赋初始值 `25.0`。

**`initialize()` 更新**：
- `crusts[e]` 从 `CrustType.OCEANIC` 改为 `CrustType.PRIMORDIAL`
- 新增 `crust_thickness.resize(count)` + 全部设 `25.0`

### 2. `plate_tectonics.gd` — 逻辑层

**`_assign_plate_properties()` 改动**：
- 删掉 `plate_crust_type` 数组及相关逻辑
- 删掉 `rng.randf() < 0.3` 那一段随机分配大陆/大洋的代码
- 删掉循环中 `grid.set_crust(lat, lon, plate_crust_type[pid])` 的填充
- 只保留角速度 `plate_angular_vel` 的生成

**`_calc_boundary_effect()` 简化**：
因为所有格子当前都是 `PRIMORDIAL`–`PRIMORDIAL`，复杂的 crust pair 分支压缩为：

| 条件 | 效果 |
|------|------|
| 汇聚 (convergence > threshold) | `strength * 1.0` — 均匀抬升 |
| 离散 (convergence < -threshold) | `-strength * 0.5` — 裂谷 |
| 转换 (其余) | `0.0` — 不变化 |

**`_compute_terrain()` 微调**：
- 删掉 `my_crust` / `n_crust` 的读取
- 边界计算不再传递 crust 参数

### 3. 不变的文件

- `planet_demo.gd` — 不修改
- `plate_generator_recursive.gd` — 不修改
- `planet_math.gd` — 不修改
- `camera_orbital.gd` — 不修改
- `planet_sphere.gd` — 不修改

## 数据流（初始化后状态）

```
每个格子:
  plates[i]          = 所属板块 ID (0~N-1)
  crusts[i]          = PRIMORDIAL (0)
  crust_thickness[i] = 25.0
  elevations[i]      = 随机噪声 (-0.5 ~ 0.5) + 边界抬升/裂谷贡献
  positions[i]       = 球面三维坐标
```

## 后续扩展预留

当前设计为以下未来功能留有接口：
- **地壳分化**：离散边界处 `crust_thickness` 变薄 → 新属性 `OCEANIC`；俯冲带上盘增厚 → 新属性 `CONTINENTAL`
- **地壳厚度驱动地形**：`elevation = f(crust_thickness)` 浮力均衡模型
- **厚度可视化**：按 `crust_thickness` 着色叠加层
