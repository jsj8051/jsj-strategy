# 板块构造地形生成系统 — 实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用纯数学方式（Voronoi 分板 + 板块边界相互作用）替换现有的地幔热扩散模拟，一次计算生成构造地形。

**Architecture:** 新建 `PlateTectonics` (RefCounted) 类，包含 `generate_plates()` → `assign_plate_properties()` → `compute_terrain()` 三步调用。保留 `PlanetMath` 工具函数，删除 `PlanetData`。重写 `planet_demo.gd` 为基于 elevation 的可视化。

**Tech Stack:** Godot 4.7, GDScript, Jolt Physics, D3D12

**文件变更总览:**

| 文件 | 操作 |
|------|------|
| `script/planet_math.gd` | **修改** — 添加球面角度距离函数 |
| `script/plate_tectonics.gd` | **新建** — 核心模块 |
| `script/planet_demo.gd` | **重写** — 使用新系统可视化 |
| `script/planet_data.gd` | **删除** |
| `scenes/planet_view.tscn` | **修改** — 删除旧资源引用 |

---

### 任务 1: PlanetMath 添加球面角度距离函数

**Files:**
- Modify: `script/planet_math.gd`

- [ ] **Step 1: 添加 `angular_distance` 静态函数**

```gdscript
## 球面角度距离（弧度）
static func angular_distance(a: Vector3, b: Vector3) -> float:
    return atan2((a.cross(b)).length(), a.dot(b))
```

添加到 `cartesian_to_lat_lon()` 之后、`generate_lat_long_sphere()` 之前。

- [ ] **Step 2: 验证编译**

这个文件没有场景依赖，直接保存即可。在 Godot 编辑器中应无报错。

- [ ] **Step 3: 提交**

```bash
git add script/planet_math.gd
git commit -m "feat: add angular_distance helper to PlanetMath"
```

---

### 任务 2: 创建 PlateTectonics 核心类

**Files:**
- Create: `script/plate_tectonics.gd`

- [ ] **Step 1: 创建文件，编写类骨架和数据定义**

```gdscript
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
```

- [ ] **Step 2: 实现 `generate_plates()` — Fibonacci 球面撒种 + Voronoi 分配**

```gdscript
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
```

- [ ] **Step 3: 实现 `assign_plate_properties()`**

```gdscript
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
```

- [ ] **Step 4: 实现 `get_neighbors()` 辅助方法**

```gdscript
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
```

- [ ] **Step 5: 实现 `compute_terrain()` — 核心地形计算**

```gdscript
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

                # 表面速度 v = ω × p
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
```

- [ ] **Step 6: 提交**

```bash
git add script/plate_tectonics.gd
git commit -m "feat: add PlateTectonics class with Voronoi plate generation and boundary terrain"
```

---

### 任务 3: 重写 planet_demo.gd — 新可视化

**Files:**
- Rewrite: `script/planet_demo.gd`

将 `planet_demo.gd` 从基于温度的热力图改为基于 elevation 的可视化，显示地形高度和板块边界。

- [ ] **Step 1: 重写完整文件**

```gdscript
extends Node3D

@export var radius: float = 30.0
@export var height_res: int = 180
@export var width_res: int = 360
@export var num_plates: int = 12
@export var random_seed: int = 42
@export var show_plate_boundaries: bool = true

var tectonics: PlateTectonics

func _ready():
    tectonics = PlateTectonics.new()
    tectonics.initialize(radius, height_res, width_res, num_plates, random_seed)

    var mesh = _build_terrain_mesh()
    var mi = MeshInstance3D.new()
    mi.mesh = mesh
    var mat = StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo = true
    mat.shading_mode = StandardMaterial3D.SHADING_MODE_UNSHADED
    mi.material_override = mat
    add_child(mi)

    if show_plate_boundaries:
        _draw_boundaries()

    print("地形范围: ", _get_elevation_range())
    print("板块数: ", num_plates)


func _build_terrain_mesh() -> ArrayMesh:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)

    var elev_min := INF
    var elev_max := -INF
    for lat in tectonics.height:
        for lon in tectonics.width:
            var v = tectonics.elevation[lat][lon]
            if v < elev_min: elev_min = v
            if v > elev_max: elev_max = v
    var elev_range = max(elev_max - elev_min, 0.001)

    for lat in tectonics.height:
        for lon in tectonics.width:
            var elev = tectonics.elevation[lat][lon]
            var t = (elev - elev_min) / elev_range
            var color = _elevation_color(t)

            var t0 = float(lat) / tectonics.height * PI
            var t1 = float(lat + 1) / tectonics.height * PI
            var p0 = float(lon) / tectonics.width * TAU
            var p1 = float(lon + 1) / tectonics.width * TAU

            var v0 = PlanetMath.sphere_point(tectonics.radius, t0, p0)
            var v1 = PlanetMath.sphere_point(tectonics.radius, t0, p1)
            var v2 = PlanetMath.sphere_point(tectonics.radius, t1, p0)
            var v3 = PlanetMath.sphere_point(tectonics.radius, t1, p1)

            var n0 = v0.normalized()
            var n2 = v2.normalized()
            var n1 = v1.normalized()
            var n3 = v3.normalized()

            st.set_normal(n0); st.set_color(color); st.add_vertex(v0)
            st.set_normal(n2); st.set_color(color); st.add_vertex(v2)
            st.set_normal(n1); st.set_color(color); st.add_vertex(v1)

            st.set_normal(n1); st.set_color(color); st.add_vertex(v1)
            st.set_normal(n2); st.set_color(color); st.add_vertex(v2)
            st.set_normal(n3); st.set_color(color); st.add_vertex(v3)

    return st.commit()


func _elevation_color(t: float) -> Color:
    # 深海 → 浅海 → 海岸 → 平原 → 丘陵 → 高山 → 雪山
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


func _draw_boundaries():
    var boundary_verts: Array[Vector3] = []
    for lat in tectonics.height:
        for lon in tectonics.width:
            var my_id = tectonics.plate_id[lat][lon]
            for n in tectonics.get_neighbors(lat, lon):
                if tectonics.plate_id[n.lat][n.lon] != my_id:
                    boundary_verts.append(tectonics.grid_centers[lat][lon])
                    break

    if boundary_verts.is_empty():
        return

    var im := ImmediateMesh.new()
    var mi := MeshInstance3D.new()
    mi.mesh = im
    im.surface_begin(Mesh.PRIMITIVE_POINTS)
    im.surface_set_color(Color(1, 1, 1))
    for p in boundary_verts:
        im.surface_add_vertex(p)
    im.surface_end()
    add_child(mi)


func _get_elevation_range() -> String:
    var min_val := INF
    var max_val := -INF
    for lat in tectonics.height:
        for lon in tectonics.width:
            var v = tectonics.elevation[lat][lon]
            if v < min_val: min_val = v
            if v > max_val: max_val = v
    return "%.3f ~ %.3f" % [min_val, max_val]
```

- [ ] **Step 2: 提交**

```bash
git add script/planet_demo.gd
git commit -m "feat: rewrite planet_demo with new tectonic terrain visualization"
```

---

### 任务 4: 清理旧代码

**Files:**
- Delete: `script/planet_data.gd`
- Modify: `scenes/planet_view.tscn`

- [ ] **Step 1: 删除 planet_data.gd**

```bash
rm script/planet_data.gd
```

- [ ] **Step 2: 更新场景文件引用**

编辑 `scenes/planet_view.tscn`，将外部位资源从 `planet_demo.gd` 引用更新为指向新的 `planet_demo.gd`（路径没变，但内容已改）。实际上路径和 UID 不变的话不报错就跳过。

检查 `planet_view.tscn` 中是否还有任何 `planet_data.gd` 的引用 — 没有的话此步跳过。

- [ ] **Step 3: 提交**

```bash
git add script/planet_data.gd scenes/planet_view.tscn
git commit -m "cleanup: remove obsolete PlanetData class"
```

---

### 任务 5: 验证运行

- [ ] **Step 1: 在 Godot 编辑器中运行场景**

开机 `planet_view.tscn`（已被设为 main scene）。检查：
- 球体显示正常，没有报错
- 球体上可以看到地形颜色变化（不再是温度颜色）
- 白色边界点显示板块边界（如果 `show_plate_boundaries` 为 true）
- 控制台输出地形范围（min ~ max）和板块数

- [ ] **Step 2: 调整参数验证**

在场景的 Planet 节点上调整导出变量：
- 修改 `num_plates`：8, 15, 20 观察不同板块数量的效果
- 修改 `random_seed`：不同种子不同世界
- 修改 `radius`：观察分辨率变化

- [ ] **Step 3: 最终提交**

```bash
git add .
git commit -m "feat: implement mathematical plate tectonics terrain generation

Replace mantle convection simulation with pure mathematical approach:
- Fibonacci sphere seeding for uniform plate distribution
- Voronoi-based cell-to-plate assignment
- Angular velocity per plate for boundary motion calculation
- One-pass boundary terrain generation (convergent/divergent/transform)
- Remove obsolete PlanetData class"
```

---

## 验证标准

1. ✅ 场景正常加载，无报错
2. ✅ 球体显示地形颜色（蓝色→绿色→棕色→白色渐变）
3. ✅ 板块边界可见（白色点标出）
4. ✅ 不同种子产生不同地形
5. ✅ 不同板块数产生不同模式
6. ✅ 控制台输出地形的 min ~ max 值
