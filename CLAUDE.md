# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

A procedural planet generation sandbox with simulated plate tectonics, built in Godot 4.7 (GDScript only). Generates a 3D sphere with lat/long grid terrain colored by tectonic plate or elevation. No game mechanics, UI, or player interaction exist yet — this is a terrain-generation prototype.

### Godot Version & Config

- **Engine**: Godot 4.7, Forward Plus renderer, Jolt Physics
- **Renderer**: Direct3D 12 on Windows
- **Main scene**: `res://scenes/planet_view.tscn` (sets `Planet` node with `planet_demo.gd` script)
- **No C#** — pure GDScript (the `.csproj` in `project.godot` is vestigial)

## Commands

| Action | Command |
|--------|---------|
| **Run in editor** | Open `project.godot` in Godot 4.7 editor, press F5 |
| **CLI run** | `"e:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --path "E:\godotGames\strategy"` |
| **Open in VS Code** | Open the folder, the `.vscode/settings.json` points to the Godot 4 exe |
| **Godot editor path** | Configured in `.vscode/settings.json` |
| **Remote** | `origin` → `https://github.com/jsj8051/jsj-strategy` |

No test framework, linter, formatter, or build step is configured.

## Architecture

### Directory Layout

```
res://script/
├── core/               # 场景树无关的数据结构与工具
│   ├── planet_grid.gd               — ECS 风格格子数据容器
│   ├── planet_math.gd               — 球面数学（静态工具）
│   ├── plate_generator_recursive.gd — 递归大圆切割生成板块
│   └── union_find.gd                — 并查集（板块合并检测用）
├── tectonics/          # 板块构造核心逻辑
│   ├── plate_tectonics.gd           — 构造管线编排器
│   ├── plate.gd                     — 板块数据结构（omega/质心/地壳属性）
│   ├── plate_forces.gd              — 受力计算（洋脊推力/板片拉力/地幔拖曳/碰撞阻力）
│   ├── boundary.gd                  — 边界数据结构（6 态类型机占位）
│   └── boundary_graph.gd            — 边界邻接表（构建/查询/增删）
├── solver/
│   └── linear_solver.gd             — 线性方程组求解器（Cholesky + CG）
└── scene/              # 场景相关（Node3D 子类）
    ├── planet_demo.gd               — 入口点：管线编排 + 3D 可视化
    ├── camera_orbital.gd            — 轨道相机（鼠标拖拽旋转/滚轮缩放/WASD）
    └── planet_sphere.gd             — 蓝色球体演示（遗留，未使用）
```

### Class Hierarchy

```
RefCounted (scene-tree independent)
  ├── PlanetGrid          — 格子数据（组件式 Packed*Array）
  ├── PlanetMath          — 静态球面数学工具
  ├── PlateGeneratorRecursive — 递归大圆切割板块生成器
  ├── UnionFind           — 并查集
  ├── Plate               — 板块实体（omega/质心/面积/地壳属性）
  ├── PlateForces         — 物理力计算（公式 2-5）
  ├── Boundary            — 边界实体（6 态类型 + ODE 占位）
  ├── BoundaryGraph       — 边界邻接表
  └── LinearSolver        — 稠密 Cholesky / CG 求解器

Node3D (scene-dependent)
  ├── planet_demo.gd      — 入口 + 可视化（地形网格/边界线/质心/法向量/中点）
  └── camera_orbital.gd   — 轨道相机
```

### Data Flow

初始化（`planet_demo.gd._ready()` → `PlateTectonics.initialize()`）：

```
PlateTectonics.initialize(radius, height_res, width_res, num_plates, seed)
  ├── _generate_plates(seed)
  │     └── PlateGeneratorRecursive.generate(grid, target_count) → Dict
  ├── _assign_plate_properties(seed)
  │     └── per-plate density (random 2.7–3.0)
  ├── _build_plates_from_grid()
  │     └── 从 grid 创建 Plate 对象列表，填充质心/面积/密度
  ├── _build_boundary_graph()
  │     └── BoundaryGraph.build_from_grid() → 构建邻接表
  ├── _solve_velocities()
  │     ├── PlateForces.ridge_push() + slab_pull() → 外力力矩 F
  │     ├── PlateForces.mantle_drag_coeff() → 阻尼刚度 K
  │     ├── LinearSolver.solve_cholesky(K, F) → Ω
  │     └── 归一化到 TARGET_MAX_OMEGA (0.3 rad/yr)
  ├── _reassign_cells_to_plates()
  │     └── Voronoi 式：每格子归到方向最接近的质心
  └── _rebuild_after_motion()
        ├── 更新板块面积统计
        ├── 重建边界图
        └── _compute_terrain() 边界收敛/离散 → 地形抬升/裂谷
```

模拟步进（`step(p_dt)` 阶段2.5 实现）：

```
step(p_dt: float):  # p_dt 单位：年
  ├── _solve_velocities()         # 重新求解力矩平衡
  ├── _advance_plate_centroids()  # 仅旋转 12 个质心（四元数），不旋转 64800 个格子
  ├── _reassign_cells_to_plates() # 格子不动，按最近质心重新归属
  └── _rebuild_after_motion()     # 重建边界图 + 地形
```

### 三种模拟模式（`planet_demo.gd.simulate_mode`）

| 模式 | 值 | 行为 |
|------|----|------|
| 单次生成 | 0 | 旧版：_ready 一次生成后不再变化 |
| 离线批跑 | 1 | _ready 一次性跑 total_time/dt 步，再构建 mesh |
| 实时观察 | 2 | _process 每帧推进 steps_per_frame 步，实时刷新 mesh |

### 物理力模型（`plate_forces.gd`）

| 力 | 公式 | 速度相关性 | 阶段 |
|---|------|-----------|------|
| 洋脊推力 (ridge push) | ρ·g·α·ΔT·h²/6 · L | 无关 | 1 |
| 板片拉力 (slab pull) | ρ·g·α·ΔT·slab·L/2 | 无关 | 1 |
| 地幔拖曳 (mantle drag) | -η·R²/h_asth · ω | 阻尼（唯一） | 1 |
| 碰撞阻力 (collision resist) | -σ_yield · L · sign(v_normal) | 速度相关 | 3（预留） |

求解方式：建立 3N×3N 刚度矩阵 K·Ω = F，Cholesky 分解求解。力矩平衡 → 归一化到 rad/yr 量级。

### 边界类型系统（`boundary.gd`）

6 态枚举：RIFTING → SPREADING → MATURE → SUBDUCTING → CLOSING → SUTURED
阶段0：全部初始化为 RIFTING，状态机占位。

### Grid Data Model (`PlanetGrid`)

球面为 `height × width` 经纬网，扁平 Packed*Array：
- `plates` (PackedInt32Array) — 所属板块
- `crusts` (PackedByteArray) — 地壳类型（PRIMORDIAL/OCEANIC/CONTINENTAL）
- `elevations` (PackedFloat32Array) — 地形高度
- `positions` (PackedVector3Array) — 球面三维坐标
- `crust_thickness` (PackedFloat32Array) — 地壳厚度 (km)
- `density` (PackedFloat32Array) — 密度 (g/cm³)
- `ages` (PackedFloat32Array) — 地壳年龄 (Myr)

索引：`entity(lat, lon)` → 扁平索引；`coords(e)` → (lat, lon)。邻域经度环绕、南北极 clamped。

### 运行时按键（`planet_demo.gd._unhandled_input`）

| 键 | 功能 |
|----|------|
| 1 | 循环切换着色模式：板块/地形/地壳类型/年龄 |
| 2 | 切换边界线显示 |
| 3 | 切换板块质心十字标记 |
| 4 | 切换边界法向量箭头 |
| 5 | 切换边界中点标记 |
| 空格 | 暂停/继续实时模拟 |
| → | 单步前进 |
| R | 重置（重新生成） |
| P | 打印验证摘要 |
| D | 打印深度诊断（写入文件） |

### Coding Conventions

- **Files**: snake_case (`plate_tectonics.gd`)
- **Classes**: PascalCase (`class_name PlateTectonics`)
- **Parameters**: `p_` prefix to avoid shadowing members
- **Private members**: `_` prefix on member vars and private methods (`_phi`, `_generate_plates`)
- **Types**: explicit type annotations on all variables and return types
- **Self**: omitted (GDScript convention)
- **RNG**: deterministically seeded with `seed`, `seed+1`, `seed+2` across pipeline stages
- **中文注释**: 代码中夹杂中文注释/文档（项目早期约定），保持风格一致

### Key Design Decisions

- **RefCounted composition** over Node inheritance for core logic — all pipeline classes are scene-tree independent
- **质心旋转法**（Voronoi 重分配）：不旋转 64800 个格子，只旋转 12 个质心，格子按最近质心重新归属。格子网格永远规则无缝。
- **Single-pass generation** with optional `step()` simulation loop
- **Recursive splitting** for plate generation (not Fibonacci+Voronoi). Larger plates split preferentially via weighted random selection, creating power-law size distribution.
- **Vertex coloring** using `StandardMaterial3D` with `vertex_color_use_as_albedo = true` and `SHADING_MODE_UNSHADED` — no textures
- **稠密 Cholesky** 用于 N≤40 的 3N×3N 系统（CPU 完全可承受）

### What's Not Implemented

- 边界状态机 ODE 演化（阶段3）
- 碰撞阻力的速度耦合项加入 K 矩阵（阶段3）
- 板块合并与裂解（阶段4）
- 地壳类型分化（阶段5）
- 后处理（侵蚀/沉积/噪声分层）
- 游戏/策略机制

## Development Notes

- **Seed-driven**: `random_seed` export on `planet_demo.gd` controls all RNG. Changing it regenerates the entire planet.
- **Tunable exports**: `radius` (30), `height_res` (180), `width_res` (360), `num_plates` (12), `simulate_mode` (0/1/2), `dt` (5e3 yr), `total_time` (5e6 yr), `steps_per_frame` (1).
- **批量验证**: `tectonics.print_validation_summary()` 在控制台打印板块/边界/omega 诊断。
- **深度诊断**: D 键或 `tectonics.print_debug_detail()` 写入 `user://debug_detail.txt`。
- **性能注意**: 实时模式每帧重建 39 万顶点 mesh，低端 GPU 可能卡顿。
- **Boundary terrain rules** in `plate_tectonics.gd._calc_boundary_effect()`:
  - Convergent: uniform uplift (×1.0)
  - Divergent: rifting (−0.5)
  - Transform: no change (0.0)
