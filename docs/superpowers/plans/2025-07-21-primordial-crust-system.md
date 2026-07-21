# 原始地壳系统实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将硬编码的大陆/大洋地壳类型分配改为统一原始地壳初始化，并给每个格子增加地壳厚度属性。

**Architecture:** 只涉及 `PlanetGrid`（数据层）和 `PlateTectonics`（逻辑层）两个文件。`planet_grid.gd` 改枚举、加属性、改初始化；`plate_tectonics.gd` 删 crust 类型分配、简化边界计算。可视化层不变。

**Tech Stack:** Godot 4.7, GDScript

---

### Task 1: 修改 PlanetGrid — 原始地壳枚举 + 地壳厚度属性

**Files:**
- Modify: `script/planet_grid.gd`

- [ ] **Step 1: 修改 CrustType 枚举，只保留 PRIMORDIAL**

将第 9 行：
```gdscript
enum CrustType { OCEANIC, CONTINENTAL }
```
改为：
```gdscript
enum CrustType { PRIMORDIAL = 0 }
```

- [ ] **Step 2: 新增 crust_thickness 组件数组**

在第 20 行附近 `var positions` 之后添加：
```gdscript
var crust_thickness: PackedFloat32Array # 地壳厚度 (km)
```

- [ ] **Step 3: 更新 initialize() — 初始化新属性**

找到第 31 行 `crusts.resize(count)` 之后，添加：
```gdscript
crust_thickness.resize(count)
```

找到第 42 行附近格子循环内部，将：
```gdscript
crusts[e] = CrustType.OCEANIC
elevations[e] = 0.0
```
改为：
```gdscript
crusts[e] = CrustType.PRIMORDIAL
crust_thickness[e] = 25.0
elevations[e] = 0.0
```

- [ ] **Step 4: 提交**

```bash
git add script/planet_grid.gd
git commit -m "refactor: change crust type to PRIMORDIAL only, add crust_thickness

- CrustType enum now only has PRIMORDIAL (OCEANIC/CONTINENTAL removed)
- Add crust_thickness PackedFloat32Array, initialized to 25.0 for all cells

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: 修改 PlateTectonics — 删 crust 类型分配 + 简化边界计算

**Files:**
- Modify: `script/plate_tectonics.gd`

- [ ] **Step 1: 删掉 plate_crust_type 成员变量**

第 13 行：
```gdscript
var plate_crust_type: Array       # [num_plates] CrustType
```
删除这一行。

- [ ] **Step 2: 修改 _assign_plate_properties() — 去掉 crust 类型分配**

找到第 41-68 行的 `_assign_plate_properties`，改为：
```gdscript
func _assign_plate_properties(seed: int):
    var rng = RandomNumberGenerator.new()
    rng.seed = seed + 1

    plate_angular_vel = []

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
```

删掉的逻辑：
- `plate_crust_type` 数组初始化
- `rng.randf() < 0.3` 的条件判断
- 填充格子 crust 类型的双层循环

- [ ] **Step 3: 简化 _compute_terrain() — 去掉 crust 参数传递**

找到第 81-111 行的 `_compute_terrain`，改为：
```gdscript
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
```

改动点：删掉 `my_crust`、`n_crust` 变量，`_calc_boundary_effect` 只传 `convergence`。

- [ ] **Step 4: 简化 _calc_boundary_effect() — 只处理 PRIMORDIAL 规则**

将第 114-133 行的 `_calc_boundary_effect` 替换为：
```gdscript
func _calc_boundary_effect(convergence: float) -> float:
    var threshold: float = 0.01
    var strength: float = abs(convergence) * 100.0

    if convergence > threshold:
        return strength * 1.0    # 汇聚 → 均匀抬升
    elif convergence < -threshold:
        return -strength * 0.5   # 离散 → 裂谷
    else:
        return 0.0               # 转换 → 不变
```

- [ ] **Step 5: 在编辑器中验证**

在 Godot 4.7 中打开项目，运行主场景 `planet_view.tscn`。验证：
- 星球正常渲染，mesh 生成无报错
- `color_by_plate = true`：按板块着色正常
- `color_by_plate = false`：按高程着色正常
- `show_plate_boundaries = true`：边界线正常绘制

- [ ] **Step 6: 提交**

```bash
git add script/plate_tectonics.gd
git commit -m "refactor: remove crust type assignment, simplify boundary calc

- Remove plate_crust_type array and all crust type assignment logic
- _calc_boundary_effect now handles PRIMORDIAL-only rules
- _compute_terrain no longer passes crust type parameters

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```
