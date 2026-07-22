# Strategy 项目 Code Wiki

> 程序化行星生成沙盒 — 基于模拟板块构造的 3D 球面地形生成原型
> 引擎：Godot 4.7（纯 GDScript） ｜ 渲染器：Forward Plus（Direct3D 12）｜ 物理：Jolt Physics

---

## 目录

1. [项目概览](#1-项目概览)
2. [技术栈与环境配置](#2-技术栈与环境配置)
3. [项目目录结构](#3-项目目录结构)
4. [整体架构](#4-整体架构)
5. [模块职责与依赖关系](#5-模块职责与依赖关系)
6. [核心类与函数说明](#6-核心类与函数说明)
7. [数据流：单次生成流水线](#7-数据流单次生成流水线)
8. [关键算法说明](#8-关键算法说明)
9. [场景结构](#9-场景结构)
10. [运行方式](#10-运行方式)
11. [编码规范](#11-编码规范)
12. [实现状态](#12-实现状态)
13. [配置与可调参数](#13-配置与可调参数)
14. [可视化与调试](#14-可视化与调试)

---

## 1. 项目概览

`strategy` 是一个**程序化行星生成沙盒**：在 3D 球面上模拟板块构造（plate tectonics），生成由"板块颜色"或"高程渐变"着色的地形网格。

**当前定位**：地形生成原型（prototype）。
- 不包含任何游戏机制、UI 或玩家交互逻辑；
- 所有计算在 `_ready()` 中一次性完成，没有 `_process()` 模拟循环；
- 目标是验证"递归大圆弧切割 + 边界收敛/离散地形规则"这条生成链路。

**核心特性**：
- 球面经纬网格（lat/long grid）作为基础数据结构；
- ECS 风格的扁平数组存储格子组件；
- 递归大圆弧切割生成板块（产生幂律大小的板块分布）；
- 基于板块角速度差计算边界收敛/离散，决定抬升/裂谷；
- 顶点着色 + 无光照材质，无贴图；
- 轨道相机交互查看。

---

## 2. 技术栈与环境配置

| 项 | 值 |
|---|---|
| 引擎 | Godot 4.7 |
| 渲染器 | Forward Plus |
| 图形驱动 | Direct3D 12（Windows） |
| 物理引擎 | Jolt Physics |
| 语言 | 纯 GDScript（项目里的 `.csproj` 是历史遗留，已废弃） |
| 主场景 | `res://scenes/planet_view.tscn`（UID `uid://q026m3wq2ns6`） |
| 工程名 | `strategy`（见 `project.godot` → `config/name`） |

**关键配置文件**：

- [project.godot](file:///e:/godotGames/strategy/project.godot) — 工程配置；
  - `run/main_scene` 指向主场景 UID；
  - `physics/3d/physics_engine="Jolt Physics"`；
  - `rendering/rendering_device/driver.windows="d3d12"`；
  - `display/window/stretch/mode="canvas_items"` + `aspect="expand"`。
- [.vscode/settings.json](file:///e:/godotGames/strategy/.vscode/settings.json) — 配置 Godot 4 编辑器路径：
  `e:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe`

---

## 3. 项目目录结构

```
strategy/
├── .vscode/
│   └── settings.json                 # Godot 编辑器路径配置
├── docs/
│   ├── superpowers/
│   │   ├── plans/                    # 实施计划文档
│   │   │   ├── 2025-07-21-plate-tectonics-implementation.md
│   │   │   └── 2025-07-21-primordial-crust-system.md
│   │   └── specs/                    # 设计规格文档
│   │       ├── 2025-07-21-plate-tectonics-design.md
│   │       └── 2025-07-21-primordial-crust-system.md
│   └── CODE_WIKI.md                  # 本文档
├── scenes/
│   ├── planet_view.tscn              # ★ 主场景（唯一在用）
│   ├── planet.tscn                   # 遗留，未使用
│   └── planet_scene.tscn             # 遗留，未使用（空场景）
├── script/
│   ├── planet_demo.gd                # ★ 主入口：运行构造管线、构建网格
│   ├── plate_tectonics.gd            # ★ 编排器：板块生成→属性→地形
│   ├── plate_generator_recursive.gd  # ★ 递归大圆弧切割板块生成器
│   ├── planet_grid.gd                # ★ ECS 风格格子数据容器
│   ├── planet_math.gd                # 静态数学工具（经纬度↔三维等）
│   ├── camera_orbital.gd             # 轨道相机（拖拽/滚轮/ WASD）
│   └── planet_sphere.gd              # 简单蓝色球体 demo（遗留，未用）
├── .editorconfig
├── .gitattributes
├── .gitignore
├── CLAUDE.md                         # Claude Code 协作指引
├── icon.svg                          # 工程图标
└── project.godot                     # Godot 工程配置
```

★ = 当前实际使用的关键文件。

---

## 4. 整体架构

### 4.1 类层次

所有核心逻辑类（场景树无关）都继承自 `RefCounted`，仅可视化/交互层继承自 `Node3D` / `Camera3D` / `Node`：

```
RefCounted (场景树无关，可独立单元测试)
  ├── PlanetGrid              — ECS 风格扁平数组格子数据容器
  ├── PlateGeneratorRecursive — 递归大圆弧切割板块生成器
  └── PlateTectonics          — 编排器：板块生成 → 属性 → 地形

Node (静态工具，不作为场景节点实例化)
  └── PlanetMath              — 静态数学：经纬度↔笛卡尔、角距、球面 Mesh

Node3D (场景节点)
  ├── planet_demo.gd          — 主入口：跑构造管线、构建着色 Mesh
  ├── planet_sphere.gd        — 简单蓝色球体 demo（遗留，未使用）
  └── camera_orbital.gd       — 轨道相机（鼠标拖拽旋转、滚轮缩放、WASD 环绕）

Camera3D
  └── camera_orbital.gd       (同上，Camera3D 是 Node3D 子类)
```

### 4.2 分层与职责

```
┌─────────────────────────────────────────────────────────────┐
│  场景/交互层 (Node3D / Camera3D)                              │
│  planet_demo.gd / camera_orbital.gd                          │
│  负责：组装 Mesh、轨道相机输入、可视化开关                      │
└────────────────────────┬────────────────────────────────────┘
                         │ 持有 / 调用
┌────────────────────────▼────────────────────────────────────┐
│  编排层 (RefCounted)                                          │
│  PlateTectonics                                               │
│  负责：管线编排（生成板块 → 赋属性 → 算地形）                  │
└──────┬───────────────────────────────────────┬──────────────┘
       │ 组合                                    │ 组合
┌──────▼──────────────┐                ┌────────▼──────────────┐
│ 数据层 (RefCounted)  │                │ 算法层 (RefCounted)    │
│ PlanetGrid           │                │ PlateGeneratorRecursive│
│ ECS 扁平数组存储      │◄───────────────│ 递归大圆弧切割         │
└──────────┬───────────┘                └───────────────────────┘
           │ 依赖
┌──────────▼───────────┐
│ 工具层 (Node 静态)    │
│ PlanetMath           │
│ 纯数学，无状态        │
└──────────────────────┘
```

### 4.3 设计要点

- **RefCounted 组合优先于 Node 继承**：核心逻辑（`PlanetGrid`、`PlateTectonics`、`PlateGeneratorRecursive`）不依赖场景树，便于脱离渲染层做单元测试与复用。
- **单次生成**：无 `_process()`、无模拟循环，整颗星球在 `_ready()` 一次性算完。
- **种子驱动**：单一 `random_seed` 控制全管线 RNG（板块生成 `seed`、属性 `seed+1`、地形 `seed+2`），改种子 = 整颗星球重新生成。
- **ECS 数据布局**：每格 = 一个 entity，组件 = `Packed*Array` 连续内存，按 entity 索引访问，缓存友好。

---

## 5. 模块职责与依赖关系

### 5.1 模块职责一览

| 模块 | 文件 | 基类 | 职责 |
|---|---|---|---|
| 主入口 | [planet_demo.gd](file:///e:/godotGames/strategy/script/planet_demo.gd) | `Node3D` | 装配构造管线、构建顶点着色 `ArrayMesh`、绘制板块边界、打印统计 |
| 编排器 | [plate_tectonics.gd](file:///e:/godotGames/strategy/script/plate_tectonics.gd) | `RefCounted` | 串联"生成板块 → 赋属性 → 算地形"三步，对外暴露 `grid` 与 `num_plates` |
| 板块生成器 | [plate_generator_recursive.gd](file:///e:/godotGames/strategy/script/plate_generator_recursive.gd) | `RefCounted` | 从整球 1 个板块出发，反复用大圆弧切割，大板块更易被切，输出板块映射与权重 |
| 格子容器 | [planet_grid.gd](file:///e:/godotGames/strategy/script/planet_grid.gd) | `RefCounted` | ECS 风格扁平数组存储所有格子组件，提供 entity 索引、邻域、批量遍历 |
| 数学工具 | [planet_math.gd](file:///e:/godotGames/strategy/script/planet_math.gd) | `Node` | 经纬度↔三维坐标、角距、经纬球面 Mesh 生成（全静态方法） |
| 轨道相机 | [camera_orbital.gd](file:///e:/godotGames/strategy/script/camera_orbital.gd) | `Camera3D` | 鼠标拖拽旋转、滚轮缩放、WASD 环绕，始终看向原点 |
| 球体 demo（遗留） | [planet_sphere.gd](file:///e:/godotGames/strategy/script/planet_sphere.gd) | `Node3D` | 调 `PlanetMath.generate_lat_long_sphere` 画蓝色球体；未在主场景使用 |

### 5.2 依赖关系图

```
planet_view.tscn (主场景)
  ├── Planet  → planet_demo.gd
  │     └── PlateTectonics.new()
  │           ├── 组合 PlanetGrid             (preload res://script/planet_grid.gd)
  │           └── 组合 PlateGeneratorRecursive (preload res://script/plate_generator_recursive.gd)
  │                 └── 调用 grid.plate_centroid() 等
  ├── Camera3D → camera_orbital.gd           (无脚本依赖)
  └── DirectionalLight3D                     (无脚本)

PlanetGrid.initialize()
  └── 调用 PlanetMath.lat_lon_to_cartesian()  (跨模块静态调用)

planet_demo.gd._build_terrain_mesh() / _draw_boundaries()
  └── 调用 PlanetMath.sphere_point()
```

**预加载常量**（见 [plate_tectonics.gd:4-5](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L4-L5)）：

```gdscript
const _PlateGen = preload("res://script/plate_generator_recursive.gd")
const _Grid     = preload("res://script/planet_grid.gd")
```

**脚本依赖汇总**：

| 脚本 | 依赖 |
|---|---|
| `planet_demo.gd` | `PlateTectonics`、`PlanetMath` |
| `plate_tectonics.gd` | `PlanetGrid`、`PlateGeneratorRecursive`（通过 preload 常量） |
| `plate_generator_recursive.gd` | 仅依赖传入的 `grid` 接口（鸭子类型） |
| `planet_grid.gd` | `PlanetMath`（用于初始化 positions） |
| `planet_math.gd` | 无依赖（纯静态） |
| `camera_orbital.gd` | 无依赖 |
| `planet_sphere.gd` | `PlanetMath` |

---

## 6. 核心类与函数说明

### 6.1 `PlanetGrid` — ECS 格子容器

[源码](file:///e:/godotGames/strategy/script/planet_grid.gd) ｜ `class_name PlanetGrid extends RefCounted`

球面被离散为 `height × width` 的经纬网格，扁平存储于 `Packed*Array`。每格即一个 entity。

#### 成员变量

| 变量 | 类型 | 说明 |
|---|---|---|
| `height` / `width` / `radius` | `int` / `int` / `float` | 网格尺寸与球半径 |
| `plates` | `PackedInt32Array` | 每格所属板块编号 |
| `crusts` | `PackedByteArray` | 地壳类型（枚举 `CrustType`，目前仅 `PRIMORDIAL = 0`） |
| `elevations` | `PackedFloat32Array` | 地形高度 |
| `positions` | `PackedVector3Array` | 球面三维坐标 |
| `crust_thickness` | `PackedFloat32Array` | 地壳厚度（km，初始 25.0） |
| `density` | `PackedFloat32Array` | 地壳密度（g/cm³，初始 2.8） |

#### 关键函数

| 函数 | 签名 | 说明 |
|---|---|---|
| `initialize` | `(p_radius, p_height, p_width)` | 分配所有数组并按经纬度填 `positions`、默认组件值 |
| `entity` | `(lat, lon) -> int` | lat/lon → 扁平索引 `lat * width + lon` |
| `coords` | `(e) -> Vector2i` | 扁平索引 → `{lat, lon}` |
| `get_plate` / `set_plate` | `(lat, lon)` | 按坐标读写板块编号 |
| `get_plate_e` / `set_plate_e` | `(e)` | 按 entity 读写板块编号 |
| `get_elevation` / `set_elevation` 等 | — | 同模式的高程/位置/厚度/密度读写器（坐标版 + entity 版） |
| `neighbors` | `(lat, lon) -> Array[int]` | 4 邻域 entity 列表；处理经度环绕与极点奇点（极点不出左右邻） |
| `neighbors_e` | `(e) -> Array[int]` | entity 版 `neighbors` |
| `for_each` | `(callback: Callable)` | 遍历所有 entity 调用回调 |
| `plate_size` | `(pid) -> int` | 某板块的格子数 |
| `plate_centroid` | `(pid) -> Vector3` | 某板块的归一化质心（无格子时返回 `Vector3.UP`） |

> 极点处理：`_is_pole(lat)` 判断首末行；极点行不附加左右邻，避免经度环绕退化。

---

### 6.2 `PlateGeneratorRecursive` — 递归板块生成器

[源码](file:///e:/godotGames/strategy/script/plate_generator_recursive.gd) ｜ `class_name PlateGeneratorRecursive extends RefCounted`

#### 算法思路

从整球 1 个板块（id=0，覆盖全部格子）开始，循环执行：

1. 按"板块大小"加权随机选一个待切板块（**大板块更易被选中** → 幂律大小分布）；
2. 计算其质心 `centroid`；
3. 随机生成方向向量 `rand_dir`，构造切割面法向 `normal = centroid × rand_dir`；
4. 统计该板块所有格子落在 `normal` 两侧的数量 `side_a` / `side_b`；
5. 若两侧均非空，则把 `side_a` 侧的格子分配给新 id，原板块缩小为 `side_b` 侧；
6. 若 `max_attempts=30` 次仍未切出，则把该板块移出 `active_plates`；
7. 直到 `next_id == num_plates` 或 `active_plates` 为空。

#### 关键函数

| 函数 | 签名 | 说明 |
|---|---|---|
| `generate` | `(grid, num_plates, seed) -> Dictionary` | 入口；返回 `{ actual_count, plate_centers, plate_weights }` |

**返回字典字段**：

| 字段 | 类型 | 含义 |
|---|---|---|
| `actual_count` | `int` | 实际生成的板块数（可能 < `num_plates`，若某些板块切不出来） |
| `plate_centers` | `Array` (Vector3) | 各板块质心 |
| `plate_weights` | `Array` (float) | 各板块格子数占比（`size / total_cells`） |

---

### 6.3 `PlateTectonics` — 编排器

[源码](file:///e:/godotGames/strategy/script/plate_tectonics.gd) ｜ `class_name PlateTectonics extends RefCounted`

#### 成员变量

| 变量 | 类型 | 说明 |
|---|---|---|
| `grid` | `_Grid` (`PlanetGrid`) | 格子容器，对外暴露 |
| `plate_centers` | `Array` (Vector3) | 板块质心 |
| `plate_angular_vel` | `Array` (Vector3) | 各板块角速度向量（轴 × 速率） |
| `plate_density` | `Array` (float) | 各板块地壳密度 |
| `plate_weights` | `Array` (float) | 各板块格子数占比 |
| `num_plates` | `int` | 实际板块数（≥3） |

#### 关键函数

| 函数 | 签名 | 说明 |
|---|---|---|
| `initialize` | `(p_radius, p_height, p_width, p_num_plates, p_seed=0)` | 总入口：建 grid → 生成板块 → 赋属性 → 算地形 |
| `_generate_plates` | `(seed)` | 调 `PlateGeneratorRecursive.generate()`，回填 `num_plates/centers/weights` |
| `_assign_plate_properties` | `(seed)` | 用 `seed+1`：每板块随机角速度轴 + 速率（0.1~0.5）+ 密度（2.7~3.0）；并把密度写到每格 |
| `_compute_terrain` | `(seed)` | 用 `seed+2`：基础噪声 ±0.5 → 叠加边界贡献 |
| `_calc_boundary_effect` | `(convergence) -> float` | 边界地形规则（见下） |

**边界地形规则**（[plate_tectonics.gd:110-119](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L110-L119)）：

| 收敛情况 | 条件 | 地形贡献 |
|---|---|---|
| 汇聚（convergent） | `convergence > 0.01` | `+abs(convergence) × 100 × 1.0`（抬升） |
| 离散（divergent） | `convergence < -0.01` | `−abs(convergence) × 100 × 0.5`（裂谷） |
| 转换（transform） | `|convergence| ≤ 0.01` | `0.0`（不变） |

其中 `convergence = rel_vel · normal`，`rel_vel = my_vel − n_vel`，`my_vel = ω × pos`（板块角速度叉位置 = 线速度）。

---

### 6.4 `PlanetMath` — 静态数学工具

[源码](file:///e:/godotGames/strategy/script/planet_math.gd) ｜ `class_name PlanetMath extends Node`（仅用其静态方法）

| 函数 | 签名 | 说明 |
|---|---|---|
| `lat_lon_to_cartesian` | `(lat_deg, lon_deg, radius) -> Vector3` | 经纬度（角度，Y 轴=北极）→ 三维坐标 |
| `sphere_point` | `(radius, theta, phi) -> Vector3` | 球坐标（弧度，theta=0 北极 / PI 南极）→ 三维坐标 |
| `cartesian_to_lat_lon` | `(pos) -> Vector2` | 三维 → 经纬度（角度） |
| `angular_distance` | `(a, b) -> float` | 球面两点角距（弧度），用 `atan2(‖a×b‖, a·b)` |
| `generate_lat_long_sphere` | `(radius, rings, segments) -> ArrayMesh` | 经纬球面 Mesh（带 UV/法线/索引），仅遗留 demo 使用 |

> 注意：`lat_lon_to_cartesian` 与 `sphere_point` 的极轴定义一致（Y 轴=极轴），但参数单位不同（角度 vs 弧度）。

---

### 6.5 `planet_demo.gd` — 主入口

[源码](file:///e:/godotGames/strategy/script/planet_demo.gd) ｜ `extends Node3D`

#### 导出变量（编辑器可调）

| 变量 | 默认 | 含义 |
|---|---|---|
| `radius` | 30.0 | 球半径 |
| `height_res` | 180 | 纬度分辨率 |
| `width_res` | 360 | 经度分辨率 |
| `num_plates` | 12 | 目标板块数 |
| `random_seed` | 42 | 全局种子 |
| `show_plate_boundaries` | true | 是否绘制黑色板块边界线 |
| `color_by_plate` | true | true=按板块着色；false=按高程渐变 |

#### 关键函数

| 函数 | 说明 |
|---|---|
| `_ready()` | 入口：`PlateTectonics.new()` → `initialize(...)` → 构建网格 → 加 `MeshInstance3D`（顶点着色 + 无光照材质）→ 可选画边界 → 打印统计 |
| `_build_terrain_mesh() -> ArrayMesh` | 遍历每格，按四角球坐标生成 2 个三角形，每格按板块色或高程色着色；用 `SurfaceTool` 提交 |
| `_elevation_color(t) -> Color` | 高程归一化值 `t∈[0,1]` → 5 段渐变（深蓝→浅蓝→绿→黄绿→棕→白） |
| `_calc_elevation_color(e, g) -> Color` | 计算全局高程 min/max → 归一化 → 调 `_elevation_color` |
| `_draw_boundaries()` | 用 `ImmediateMesh` 画相邻异板块格之间的黑色线段（经向 + 纬向） |
| `_get_elevation_range() -> String` | 返回 `"min ~ max"` 高程范围字符串 |

**板块调色板**：用黄金角 `0.618033988749895` 在 HSV 空间分布色相，`S=0.8, V=0.95`，保证板块色相互相区分（见 [planet_demo.gd:43-46](file:///e:/godotGames/strategy/script/planet_demo.gd#L43-L46)）。

---

### 6.6 `camera_orbital.gd` — 轨道相机

[源码](file:///e:/godotGames/strategy/script/camera_orbital.gd) ｜ `extends Camera3D`

#### 导出变量

| 变量 | 默认 | 含义 |
|---|---|---|
| `min_distance` / `max_distance` | 5.0 / 200.0 | 距离上下限 |
| `start_distance` | 80.0 | 初始距离 |
| `zoom_speed` | 3.0 | 滚轮单步缩放 |
| `rotate_speed` | 0.005 | 鼠标拖拽旋转系数 |
| `key_speed` | 2.0 | WASD 环绕速度 |

#### 输入映射

| 输入 | 行为 |
|---|---|
| 鼠标左键拖拽 | 改变 `_phi` / `_theta`（环绕） |
| 滚轮上/下 | 距离 ± `zoom_speed`（钳制在 `[min_distance, max_distance]`） |
| W / S | `_theta` ∓（俯仰） |
| A / D | `_phi` ±（方位） |

`_theta` 始终钳制在 `[0.05, PI - 0.05]` 防止极点奇异。相机始终 `look_at(Vector3.ZERO)`。

---

## 7. 数据流：单次生成流水线

所有计算在 [planet_demo.gd._ready()](file:///e:/godotGames/strategy/script/planet_demo.gd#L14-L31) 中一次性完成：

```
_ready()
  │
  ├── tectonics = PlateTectonics.new()
  ├── tectonics.initialize(radius, height_res, width_res, num_plates, random_seed)
  │     │
  │     ├── grid = PlanetGrid.new()
  │     │     └── grid.initialize(radius, height, width)
  │     │           └── 每格 positions[e] = PlanetMath.lat_lon_to_cartesian(...)
  │     │           └── 默认组件：plates=0, crusts=PRIMORDIAL, thickness=25.0, density=2.8, elev=0
  │     │
  │     ├── _generate_plates(seed)                                  # RNG: seed
  │     │     └── PlateGeneratorRecursive.generate(grid, num_plates, seed)
  │     │           └── 递归大圆弧切割 → grid.plates 写入板块 id
  │     │           └── 返回 { actual_count, plate_centers, plate_weights }
  │     │
  │     ├── _assign_plate_properties(seed+1)                        # RNG: seed+1
  │     │     └── 每板块：随机角速度轴 + 速率(0.1~0.5) + 密度(2.7~3.0)
  │     │     └── 把板块密度写到每格 grid.density
  │     │
  │     └── _compute_terrain(seed+2)                                # RNG: seed+2
  │           ├── 每格基础噪声 elevations[e] = randf_range(-0.5, 0.5)
  │           └── 每格遍历 4 邻域：
  │                 若邻居属于异板块：
  │                   my_vel  = ω_my   × pos_my
  │                   n_vel   = ω_n    × pos_n
  │                   rel_vel = my_vel − n_vel
  │                   normal  = (pos_my − pos_n).normalized()
  │                   convergence = rel_vel · normal
  │                   contrib = _calc_boundary_effect(convergence)
  │                 elevations[e] += avg(contribs)
  │
  ├── mesh = _build_terrain_mesh()
  │     └── 遍历每格 → 2 三角形 → SurfaceTool → ArrayMesh
  │     └── 顶点颜色 = plate_colors[plates[e]]  或  _calc_elevation_color(e)
  │
  ├── MeshInstance3D + StandardMaterial3D
  │     └── vertex_color_use_as_albedo = true
  │     └── shading_mode = SHADING_MODE_UNSHADED
  │
  ├── (可选) _draw_boundaries() → ImmediateMesh 黑色线段
  │
  └── print(地形范围, 板块数)
```

---

## 8. 关键算法说明

### 8.1 递归大圆弧切割（板块生成）

**目标**：在球面上产生大小不一、形状自然的板块划分。

**关键设计**：

1. **加权随机选板块**：以"板块格子数"为权重做加权抽样。大板块更易被选中 → 大板块更易被切 → 自然产生幂律大小分布（少数大板块 + 多数小板块）。
2. **大圆弧切割**：选定板块后，过其质心 `centroid` 的平面把球切成两半。平面法向 `normal = centroid × rand_dir`，`rand_dir` 是单位随机向量。两侧格子用 `positions[e] · normal` 的正负号判定归属。
3. **退化保护**：若 `normal.length_squared() < 0.001`（质心与随机方向共线）则跳过；若 30 次尝试仍切不出有效二分则把该板块移出 active 集合。
4. **幂律保证**：因为每次切割后**原板块保留**（缩为 side_b），新板块 id 递增，下一轮选板块时仍按新尺寸加权 → 大板块持续被切分直到尺寸下降到均值附近。

### 8.2 边界收敛与地形

**线速度近似**：板块 `i` 上某点 `pos` 的线速度 ≈ `ω_i × pos`（刚体球面旋转）。

**收敛判定**：两邻格相对速度 `rel_vel = my_vel − n_vel`，沿"指向邻居"法向 `normal = (pos_my − pos_n).normalized()` 的分量 `convergence = rel_vel · normal`：

- `convergence > 0`：相对速度沿"远离邻居"方向 → 两块在互相挤压 → **汇聚边界 → 抬升**（×1.0）；
- `convergence < 0`：相对速度沿"接近邻居"方向 → 两块在互相拉开 → **离散边界 → 裂谷**（×-0.5）；
- `|convergence| ≤ 0.01`：**转换边界 → 不变**。

**强度放大**：`strength = abs(convergence) × 100.0`，把微小的角速度差放大到可视觉分辨的高度。

### 8.3 顶点着色与无光照材质

- `StandardMaterial3D.vertex_color_use_as_albedo = true`：用顶点颜色作 albedo；
- `SHADING_MODE_UNSHADED`：完全关闭光照，颜色即最终输出（地形为纯展示用途，不需要光照信息）；
- 板块色采用黄金角色相分布，HSV 饱和度/明度固定，保证视觉上板块之间区分度高。

### 8.4 经纬网格的极点处理

- 经度环绕：`(lon ± 1 + width) % width`；
- 极点奇点：首行 `lat=0`（北极）与末行 `lat=height-1`（南极）不附加左右邻，避免所有经度格子被当成同一格的邻居（否则会导致极点格被错误地与所有经度上的格子做边界检测）。

---

## 9. 场景结构

### 9.1 主场景 [planet_view.tscn](file:///e:/godotGames/strategy/scenes/planet_view.tscn)

```
World (Node3D)
├── Planet (Node3D)              — script: planet_demo.gd
├── Camera3D (Camera3D)          — script: camera_orbital.gd
└── DirectionalLight3D           — transform: 倾斜 45° 方向光
```

主场景由 `project.godot` 的 `run/main_scene="uid://q026m3wq2ns6"` 指定。

### 9.2 遗留场景（未使用）

- [planet.tscn](file:///e:/godotGames/strategy/scenes/planet.tscn) — `Node2D` 根 + `Node3D` 子节点挂 `planet_sphere.gd`；
- [planet_scene.tscn](file:///e:/godotGames/strategy/scenes/planet_scene.tscn) — 空的 `Node2D` 根 + 空 `Planet (Node2D)`。

---

## 10. 运行方式

### 10.1 编辑器内运行

1. 用 Godot 4.7 打开 `e:\godotGames\strategy\project.godot`；
2. 按 **F5**（运行主场景）。

### 10.2 命令行运行

```powershell
& "e:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --path "E:\godotGames\strategy"
```

### 10.3 VS Code 集成

打开 `e:\godotGames\strategy` 文件夹，`.vscode/settings.json` 已配置 Godot 4 编辑器路径，可配合 Godot Tools 插件使用。

### 10.4 测试 / 构建

> 项目**未配置**任何测试框架、Linter、Formatter 或构建步骤（无 `test/`、无 CI 配置、无格式化工具）。

---

## 11. 编码规范

| 维度 | 约定 |
|---|---|
| 文件名 | snake_case（如 `plate_tectonics.gd`） |
| 类名 | PascalCase（`class_name PlateTectonics`） |
| 参数 | `p_` 前缀（避免与成员变量遮蔽） |
| 私有成员 | 成员变量与方法 `_` 前缀（`_phi`、`_generate_plates`） |
| 类型 | 所有变量与返回值显式类型标注 |
| `self` | 省略（GDScript 惯例） |
| RNG | 分阶段确定性种子：`seed`、`seed+1`、`seed+2` |

---

## 12. 实现状态

### 12.1 已实现

- 经纬球面网格 + ECS 扁平数组存储；
- 递归大圆弧切割板块生成（幂律大小分布）；
- 板块角速度 + 边界收敛/离散/转换地形规则；
- 顶点着色（板块色 / 高程渐变）+ 无光照材质；
- 板块边界线可视化（ImmediateMesh）；
- 轨道相机交互（鼠标 + WASD）；
- 种子驱动的可复现生成。

### 12.2 未实现（按设计文档）

- 逐步模拟（`step(delta_time)` 模拟循环）；
- 板块在应力下分裂；
- 高程导出；
- 后处理：侵蚀、沉积、噪声分层；
- 任何游戏/策略机制、UI、玩家交互。

---

## 13. 配置与可调参数

### 13.1 planet_demo.gd 导出变量

| 变量 | 默认 | 推荐范围 | 影响 |
|---|---|---|---|
| `radius` | 30.0 | 10~100 | 球大小；不影响生成逻辑 |
| `height_res` | 180 | 90~360 | 纬度格数；↑ 精度 ↑ 内存 |
| `width_res` | 360 | 180~720 | 经度格数；↑ 精度 ↑ 内存 |
| `num_plates` | 12 | 3~30 | 目标板块数（实际可能略少） |
| `random_seed` | 42 | 任意整数 | 改种子 = 整颗星重生成 |
| `show_plate_boundaries` | true | bool | 是否叠加黑色边界线 |
| `color_by_plate` | true | bool | true=板块色 / false=高程色 |

### 13.2 camera_orbital.gd 导出变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `min_distance` / `max_distance` | 5.0 / 200.0 | 缩放上下限 |
| `start_distance` | 80.0 | 启动距离 |
| `zoom_speed` | 3.0 | 滚轮单步距离变化 |
| `rotate_speed` | 0.005 | 拖拽旋转灵敏度 |
| `key_speed` | 2.0 | WASD 速度（弧度/秒） |

### 13.3 内部硬编码常量

| 位置 | 常量 | 含义 |
|---|---|---|
| [plate_generator_recursive.gd:19](file:///e:/godotGames/strategy/script/plate_generator_recursive.gd#L19) | `max_attempts = 30` | 单板块切割最大尝试次数 |
| [plate_tectonics.gd:57](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L57) | `randf_range(0.1, 0.5)` | 板块角速度速率范围 |
| [plate_tectonics.gd:59](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L59) | `randf_range(2.7, 3.0)` | 板块密度范围（g/cm³） |
| [plate_tectonics.gd:111-112](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L111-L112) | `threshold=0.01`, `×100.0` | 收敛阈值与强度放大 |
| [plate_tectonics.gd:115-117](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L115-L117) | `1.0` / `−0.5` / `0.0` | 汇聚/离散/转换系数 |
| [planet_grid.gd:47-48](file:///e:/godotGames/strategy/script/planet_grid.gd#L47-L48) | `25.0` km / `2.8` g/cm³ | 初始地壳厚度/密度 |
| [planet_demo.gd:45](file:///e:/godotGames/strategy/script/planet_demo.gd#L45) | `0.618033988749895` | 黄金角（板块色相分布） |

---

## 14. 可视化与调试

### 14.1 控制台输出

`_ready()` 结束时打印：

```
地形范围: <min> ~ <max>
板块数: <num_plates>
```

可据此快速验证不同种子下的高程范围与实际板块数。

### 14.2 可视化开关

- `color_by_plate`：true 时按板块色着色（默认，便于看板块形状）；false 时按高程 5 段渐变（深蓝→白）；
- `show_plate_boundaries`：是否叠加黑色板块边界线（ImmediateMesh，PRIMITIVE_LINES）。

### 14.3 相机操作

| 操作 | 行为 |
|---|---|
| 鼠标左键拖拽 | 环绕星球 |
| 滚轮 | 缩放（5 ~ 200 距离单位） |
| W / S | 俯仰 |
| A / D | 方位旋转 |

### 14.4 调参建议

- **板块太碎/太少**：调大/调小 `num_plates`；若实际数总小于目标，检查 `max_attempts` 与种子；
- **地形起伏太弱**：调大 [plate_tectonics.gd:112](file:///e:/godotGames/strategy/script/plate_tectonics.gd#L112) 的 `×100.0` 放大系数；
- **裂谷太深**：调小 `_calc_boundary_effect` 中 `−0.5` 的绝对值；
- **极点附近异常**：检查 [planet_grid.gd._is_pole](file:///e:/godotGames/strategy/script/planet_grid.gd#L133-L134) 与 `neighbors` 的极点跳过逻辑。

---

## 附录 A：脚本文件速查表

| 文件 | class_name | 基类 | 行数 | 角色 |
|---|---|---|---|---|
| [planet_demo.gd](file:///e:/godotGames/strategy/script/planet_demo.gd) | — | `Node3D` | 150 | 主入口 |
| [plate_tectonics.gd](file:///e:/godotGames/strategy/script/plate_tectonics.gd) | `PlateTectonics` | `RefCounted` | 119 | 编排器 |
| [plate_generator_recursive.gd](file:///e:/godotGames/strategy/script/plate_generator_recursive.gd) | `PlateGeneratorRecursive` | `RefCounted` | 94 | 板块生成器 |
| [planet_grid.gd](file:///e:/godotGames/strategy/script/planet_grid.gd) | `PlanetGrid` | `RefCounted` | 160 | ECS 数据容器 |
| [planet_math.gd](file:///e:/godotGames/strategy/script/planet_math.gd) | `PlanetMath` | `Node` | 71 | 静态数学 |
| [camera_orbital.gd](file:///e:/godotGames/strategy/script/camera_orbital.gd) | — | `Camera3D` | 70 | 轨道相机 |
| [planet_sphere.gd](file:///e:/godotGames/strategy/script/planet_sphere.gd) | — | `Node3D` | 22 | 遗留 demo |

## 附录 B：关键术语

| 术语 | 含义 |
|---|---|
| **Entity** | ECS 术语，本项目中 = 一个经纬网格格子 |
| **Component** | ECS 术语，本项目中 = `plates` / `elevations` / `positions` 等扁平数组 |
| **板块（Plate）** | 球面上一片连续格子集合，由递归切割产生，每格记录所属板块 id |
| **大圆弧（Great circle）** | 过球心的平面与球面的交线，本项目用作切割板块的工具 |
| **角速度（Angular velocity）** | 板块绕某轴的旋转速率，向量方向 = 旋转轴，模长 = 速率 |
| **收敛（Convergence）** | 两板块相对线速度沿法向的分量，正=汇聚，负=离散，零=转换 |
| **PRIMORDIAL 地壳** | `CrustType` 枚举当前唯一值，表示原始地壳（未来将细分大洋/大陆等） |

---

*本文档基于代码现状生成，与 `CLAUDE.md` 及 `docs/superpowers/` 下的设计文档配套阅读。*
