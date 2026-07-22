# 板块动力学数学模型 — 实施差距分析与代码实现计划

> 对照《板块动力学数学模型实现报告》（下称"报告"，2026-07-21）与当前 `strategy` 项目代码现状，梳理已实现 / 部分实现 / 缺失部分，提出可落地的分阶段代码实现计划。
>
> 项目当前状态详见 [docs/CODE_WIKI.md](./CODE_WIKI.md)。

---

## 一、总体对照结论

| 维度 | 报告目标 | 当前项目 | 状态 |
|---|---|---|---|
| 方法论 | 力网络模型（力矩平衡+边界状态机） | 格子查表（随机速度+查表地形） | **范式不同** |
| 速度来源 | 力矩平衡推导（代数解） | `rng.randf_range(0.1, 0.5)` 随机赋值 | **缺失** |
| 模拟方式 | `step(dt)` 循环推进 | `_ready()` 单次生成 | **缺失** |
| 边界演化 | 6 态状态机 + ODE | 3 态瞬时判定（convergent/divergent/transform） | **缺失** |
| 涌现行为 | 威尔逊旋回、俯冲启动、超大陆裂解 | 无 | **缺失** |
| 地形生成 | Airy 均衡 + 年龄-深度 + 造山/岛弧/热点 + 侵蚀 | 简单收敛抬升/离散裂谷 | **部分** |
| 板块合并/裂解 | 完整 | 无 | **缺失** |

**核心结论**：当前项目属于报告表 1 中的"格子查表"范式，与报告主张的"力网络模型"是**范式差距**，不是局部功能差距。要从当前状态升级到报告目标，需要重写动力学核心，但可保留现有的网格数据结构、可视化层、相机交互。

---

## 二、逐模块对照

### 2.1 板块初始化（报告第二章）

| 报告要求 | 当前实现 | 状态 | 文件位置 |
|---|---|---|---|
| 斐波那契球面分布种子点 | 递归大圆弧切割（无显式种子点） | ⚠️ 替代方案 | [plate_generator_recursive.gd](../script/plate_generator_recursive.gd) |
| 球面 Voronoi 分割 | 大圆弧反复切割 | ⚠️ 替代方案 | 同上 |
| 板块状态向量（5 量）| 部分有 | ⚠️ 部分 | [plate_tectonics.gd:42-65](../script/plate_tectonics.gd#L42-L65) |
| — 角速度 ω_i | 随机赋值（应零向量或力平衡决定） | ❌ 错误 | `_assign_plate_properties` |
| — 面积 A_i | 通过格子数隐式有 | ✅ | `plate_weights` |
| — 平均地壳年龄 age_i | 无 | ❌ 缺失 | — |
| — 地壳类型（OCEANIC/CONTINENTAL/MIXED）| 仅 `PRIMORDIAL` 单值 | ❌ 缺失 | [planet_grid.gd:9](../script/planet_grid.gd#L9) |
| — 平均地壳厚度 H_i | 有（25.0 km 均匀）| ⚠️ 未分化 | [planet_grid.gd:47](../script/planet_grid.gd#L47) |
| 边界图（邻接表 + 法向量 + 类型）| 无显式边界数据结构 | ❌ 缺失 | — |
| 并查集管理连通性 | 无 | ❌ 缺失 | — |

**可复用**：`PlanetGrid` 的 ECS 扁平数组布局、`plate_centroid()` 质心计算、邻域查询。

### 2.2 板块运动动力学（报告第三章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| 洋脊推力 f_rp（公式 2） | 无 | ❌ 缺失 |
| 板片拉力 f_sp（公式 3） | 无 | ❌ 缺失 |
| 地幔拖曳力 f_md（公式 4，唯一速度相关）| 无 | ❌ 缺失 |
| 碰撞阻力 f_cr（公式 5） | 无 | ❌ 缺失 |
| 力矩平衡线性系统 K·Ω = F（公式 6-7）| 无 | ❌ 缺失 |
| 稀疏 Cholesky / CG 求解 | 无 | ❌ 缺失 |
| 线速度 v = ω × r（公式 8） | ✅ 已在 `_compute_terrain` 中使用 | ✅ 可复用 |

**关键差距**：当前 [plate_tectonics.gd:57](../script/plate_tectonics.gd#L57) 用 `rng.randf_range(0.1, 0.5)` 直接赋角速度，违背报告核心主张"速度从输入变为输出"。

### 2.3 板块位置推进（报告第四章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| 欧拉旋转推进（四元数）| 无 | ❌ 缺失 |
| 时间步长 dt = dx / v_max（公式 9）| 无 | ❌ 缺失 |
| 边界拓扑更新（球面 Voronoi 重分割）| 无 | ❌ 缺失 |
| `_process()` 模拟循环 | 无（仅 `_ready()` 单次）| ❌ 缺失 |

### 2.4 边界演化与涌现（报告第五章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| 边界 ODE（俯冲量/年龄/应力/板片长度）| 无 | ❌ 缺失 |
| 6 态状态机（RIFTING/SPREADING/MATURE/SUBDUCTING/CLOSING/SUTURED）| 3 态瞬时判定 | ❌ 缺失 |
| 威尔逊旋回涌现 | 无 | ❌ 缺失 |
| 俯冲启动判据（公式 10）| 无 | ❌ 缺失 |
| 超大陆裂解（1D 热扩散，公式 11）| 无 | ❌ 缺失 |

**当前 3 态判定**（[plate_tectonics.gd:110-119](../script/plate_tectonics.gd#L110-L119)）只是瞬时收敛符号判定，无状态记忆、无演化、无转换。

### 2.5 板块合并与裂解（报告第六章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| 合并检测（SUTURED + 陆壳接触 80%）| 无 | ❌ 缺失 |
| 合并操作（融合像素/面积/厚度/邻接表）| 无 | ❌ 缺失 |
| 裂解检测（应力 > 屈服强度）| 无 | ❌ 缺失 |
| 裂解操作（沿裂解线分组 + RIFTING 边界）| 无 | ❌ 缺失 |

### 2.6 地形生成（报告第七章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| 边界类型→地形操作映射（表 5） | 简化版（汇聚→抬升、离散→裂谷、转换→0）| ⚠️ 部分 |
| Airy 均衡高程（公式 12） | 无（虽然有 thickness/density 数据但未用）| ❌ 缺失 |
| 海底年龄-深度关系（公式 13） | 无 | ❌ 缺失 |
| 造山带（公式 14，高斯衰减） | 无 | ❌ 缺失 |
| 岛弧与海沟 | 无 | ❌ 缺失 |
| 热点火山链 | 无 | ❌ 缺失 |
| 侵蚀后处理（水力 + 热扩散） | 无 | ❌ 缺失 |

### 2.7 模拟主循环（报告第八章）

| 报告要求 | 当前实现 | 状态 |
|---|---|---|
| `simulate(seed, N, total_time, dt)` 主循环 | 无 | ❌ 缺失 |
| 力求解 → 位置推进 → 边界更新 → 地形生成 | 无 | ❌ 缺失 |

### 2.8 可视化与交互（报告未涉及，项目已有）

| 能力 | 当前实现 | 状态 |
|---|---|---|
| 顶点着色 Mesh | ✅ | 可复用 |
| 板块边界线绘制 | ✅ | 可复用 |
| 轨道相机 | ✅ | 可复用 |
| 种子驱动 RNG | ✅ | 可复用 |

---

## 三、可复用资产清单

升级范式时**不需要推倒重来**，以下资产可直接复用或少量改造：

1. **`PlanetGrid` ECS 数据容器** — 增加 `age`、`crust_type` 字段即可；
2. **`PlanetMath` 静态数学** — 经纬度↔笛卡尔、角距、球面点都可直接用；
3. **`planet_demo.gd` 的 Mesh 构建与可视化** — 改为消费 `step(dt)` 的结果；
4. **`camera_orbital.gd` 轨道相机** — 完全复用；
5. **`PlanetGrid.plate_centroid()` / `neighbors()`** — 力网络模型仍需要；
6. **种子驱动 RNG 约定**（`seed`/`seed+1`/`seed+2`）— 可扩展为 `seed+k` 分阶段；
7. **顶点着色 + 无光照材质** — 可复用，地形可视化只需替换颜色来源。

---

## 四、代码实现计划（6 阶段）

### 设计原则

- **保留RefCounted组合模式**：新模块仍继承 `RefCounted`，不依赖场景树；
- **逐步替换不破坏现有可视化**：每个阶段都能跑、能看；
- **遵循编码规范**：snake_case 文件、PascalCase 类、`p_` 参数前缀、显式类型；
- **GDScript 纯实现**：不引入 C# / GDExtension，N≤40 时稠密线性代数足够；
- **每阶段产出可验证**：用控制台打印 + 可视化双通道验证。

---

### 阶段 0：数据结构升级（基础前置）

**目标**：扩展 `PlanetGrid` + 新增 `Plate` / `Boundary` 数据类，为力网络模型铺路。

**改动文件**：

1. **修改 [script/planet_grid.gd](../script/planet_grid.gd)**
   - 新增组件数组：
     - `ages: PackedFloat32Array` — 每格地壳年龄（Ma）
     - `crust_types: PackedByteArray` — 每格地壳类型（OCEANIC=0/CONTINENTAL=1）
   - `CrustType` 枚举扩展为 `{ PRIMORDIAL=0, OCEANIC=1, CONTINENTAL=2 }`
   - `initialize()` 中按面积比例分配陆壳/洋壳（地球约 40%/60%）
   - 新增 `get_age_e` / `set_age_e` / `get_crust_type_e` 等访问器

2. **新建 `script/plate.gd`** — `class_name Plate extends RefCounted`
   - 字段：`id`、`omega: Vector3`、`centroid: Vector3`、`area: float`、`age: float`、`type: int`、`crust_thickness: float`、`density: float`、`boundary_ids: Array[int]`
   - 方法：`merge(other: Plate)`、`compute_centroid_from_grid(grid)`

3. **新建 `script/boundary.gd`** — `class_name Boundary extends RefCounted`
   - 字段：`id`、`plate_a: int`、`plate_b: int`、`length: float`、`normal: Vector3`、`type: int`（6 态枚举）、`age: float`、`stress: float`、`subducted_volume: float`、`slab_length: float`
   - `BoundaryType` 枚举：`RIFTING/SPREADING/MATURE/SUBDUCTING/CLOSING/SUTURED`
   - 方法：`update_ode(dt)`、`check_transition(plates) -> int`

4. **新建 `script/boundary_graph.gd`** — `class_name BoundaryGraph extends RefCounted`
   - 邻接表存储板块间边界
   - 方法：`build_from_grid(grid)`、`add(a, b)`、`remove(a, b)`、`get(a, b) -> Boundary`、`neighbors_of(plate_id) -> Array[int]`

5. **新建 `script/union_find.gd`** — `class_name UnionFind extends RefCounted`
   - 标准并查集，用于板块连通性管理

**验证**：`_ready()` 中调用 `BoundaryGraph.build_from_grid(grid)`，打印边界数、平均长度；与现有可视化对比板块边界线无变化。

---

### 阶段 1：力网络模型核心（替换随机速度）

**目标**：实现四种力 + 力矩平衡线性系统，让板块速度由物理推导得出。

**改动文件**：

1. **新建 `script/plate_forces.gd`** — `class_name PlateForces extends RefCounted`
   - 静态方法（或纯函数）计算四种力：
     - `ridge_push(boundary, plate, grid) -> Vector3`（公式 2）
     - `slab_pull(boundary, plate, grid) -> Vector3`（公式 3）
     - `mantle_drag(plate, omega) -> Vector3`（公式 4，唯一速度相关）
     - `collision_resist(boundary, plate, grid) -> Vector3`（公式 5）
   - 物理常量集中定义：`ρ_m=3300`、`g=9.81`、`α=3e-5`、`κ=1e-6`、`η_asth=1e21`、`σ_yield=300e6` 等

2. **新建 `script/linear_solver.gd`** — `class_name LinearSolver extends RefCounted`
   - `static func solve_cholesky(K: Array, F: Array) -> Array` — 稠密 Cholesky 分解（N≤40 时 O(N³) 完全可接受，约 64000 次运算/步）
   - `static func solve_cg(K, F, max_iter=100, tol=1e-6) -> Array` — 共轭梯度法（备用，N 大时用）
   - 注：GDScript 无稀疏矩阵库，N≤40 用稠密即可；后续若扩展到 N>100 再考虑稀疏

3. **修改 [script/plate_tectonics.gd](../script/plate_tectonics.gd)**
   - 新增字段：`plates: Array[Plate]`、`boundaries: BoundaryGraph`、`K_matrix: Array`、`F_vector: Array`
   - 替换 `_assign_plate_properties()`：
     - 删除 `rng.randf_range(0.1, 0.5)` 随机赋角速度
     - 改为 `_solve_velocities(seed+1)`：组装 K/F → 调 `LinearSolver.solve_cholesky` → 写入 `plates[i].omega`
   - 新增 `_assemble_stiffness()`：构建 N×N 刚度矩阵（对角=地幔拖曳+边界耦合和，非对角=共享边界耦合）
   - 新增 `_assemble_forces()`：构建 N×3 外力向量（每板块三分量）
   - 新增 `_solve_velocities(seed)`：组装 → 求解 → 回填

**验证**：
- 打印每板块解得的 `omega` 与受力分量；
- 关键验证点（报告调参指南）：**有俯冲边界的板块速度应明显更快** — 当前阶段俯冲边界还用初始猜测，但力网络结构应已能体现"力→速度"因果链。

---

### 阶段 2：位置推进与模拟循环

**目标**：从单次生成升级为 `step(dt)` 模拟循环。

**改动文件**：

1. **修改 `script/plate_tectonics.gd`**
   - 新增 `step(dt: float) -> void`：
     1. `_solve_velocities()` — 力矩平衡求速度
     2. `v_max = max_velocity(plates)`，`step_dt = min(dt, dx / v_max)`
     3. `_advance_plates(step_dt)` — 欧拉旋转推进每板块所有格子
     4. `_update_boundary_topology()` — 重新构建 `BoundaryGraph`
   - 新增 `_advance_plates(dt)`：用 Godot `Quaternion.from_axis_angle(axis, angle)` 旋转每板块所有 `grid.positions[e]`
   - 改造 `initialize()`：只做初始化，不再调 `_compute_terrain`（地形改为循环末或最终生成）

2. **修改 [script/planet_demo.gd](../script/planet_demo.gd)**
   - 改 `_ready()`：调 `tectonics.initialize(...)` 后，启动模拟循环
   - 两种模式：
     - **离线批跑模式**：`for i in total_steps: tectonics.step(dt)` 后一次性构建 Mesh
     - **实时观察模式**：在 `_process(delta)` 中每帧调 `tectonics.step(frame_dt)`，并刷新 Mesh（用于观察演化）
   - 新增导出变量：`simulate_mode: int`（0=单次生成旧版/1=离线批跑/2=实时观察）、`total_time: float`、`dt: float`、`steps_per_frame: int`

**验证**：
- 实时观察模式下能看到板块漂移；
- 离线批跑模式下打印每 100 步的板块数、最大速度、总位移。

---

### 阶段 3：边界演化与状态机

**目标**：实现 6 态状态机 + ODE + 威尔逊旋回涌现。

**改动文件**：

1. **完善 `script/boundary.gd`**
   - `update_ode(dt)` 实现（对应报告 5.1 伪代码）：
     - `subducted_volume += max(0, -v_normal) * length * dt`
     - 离散时 `age = 0`，否则 `age += dt`
     - 汇聚时 `stress += abs(v_normal) * stress_rate * dt`，否则 `stress *= exp(-dt/tau)`
     - `slab_length = subducted_volume / length`

2. **新建 `script/boundary_state_machine.gd`** — `class_name BoundaryStateMachine extends RefCounted`
   - `static func transition(b: Boundary, plates: Array, grid: PlanetGrid) -> int` — 实现表 4 的 6 态转换规则
   - `static func check_subduction_initiation(b: Boundary, plates, grid) -> bool` — 公式 10 判据
   - `static func check_supercontinent_rift(plates, grid) -> Array[Vector3]` — 超大陆裂解点检测（1D 热扩散解析解，公式 11）

3. **修改 `script/plate_tectonics.gd`**
   - `step(dt)` 中新增步骤 4：遍历所有边界调 `update_ode` + `transition`
   - 新增 `_check_subduction_initiation()`、`_check_supercontinent_rift()`

**验证**：
- 设置一个初始纯离散边界的场景，跟踪其状态序列：RIFTING→SPREADING→MATURE→SUBDUCTING→CLOSING→SUTURED→RIFTING（威尔逊旋回完整一周）；
- 打印每状态的进入时间，验证与地球物理典型时间尺度一致（80 Ma 触发俯冲等）。

---

### 阶段 4：板块合并与裂解

**目标**：实现拓扑变化，让超大陆聚合与裂解成为可能。

**改动文件**：

1. **完善 `script/plate.gd`**
   - `merge(other: Plate)` 实现报告 6.1 伪代码
   - `static func rift(plate, rift_line, grid) -> Array[Plate]` 实现报告 6.2 伪代码

2. **新建 `script/plate_topology.gd`** — `class_name PlateTopology extends RefCounted`
   - `static func check_mergers(plates, boundaries, grid) -> Array` — 扫描 SUTURED + 80% 陆壳接触
   - `static func check_rifting(plates, boundaries, grid, hotspots) -> Array` — 扫描应力超限或地幔柱触发
   - 调用 `UnionFind` 维护连通性

3. **修改 `script/plate_tectonics.gd`**
   - `step(dt)` 中新增步骤 5：`PlateTopology.check_mergers` + `check_rifting`
   - 合并/裂解后重建 `BoundaryGraph` 与 `plates` 数组

**验证**：
- 跟踪 `plates.size()` 随时间变化曲线；
- 验证超大陆形成（N 下降）→ 裂解（N 上升）的周期性。

---

### 阶段 5：地形生成升级

**目标**：用动力学状态驱动地形，替换当前简化版 `_compute_terrain`。

**改动文件**：

1. **新建 `script/terrain_generator.gd`** — `class_name TerrainGenerator extends RefCounted`
   - `static func generate(plates, boundaries, grid, hotspots) -> void` — 主入口
   - 子方法：
     - `_apply_airy_isostasy(grid)` — 公式 12，按地壳厚度/密度算基础高程
     - `_apply_age_depth(boundaries, grid)` — 公式 13，洋壳年龄-深度
     - `_apply_ridge_terrain(b, grid)` — 洋脊地形
     - `_apply_trench_arc(b, grid)` — 海沟+岛弧
     - `_apply_mountain(b, grid)` — 造山带（公式 14，高斯衰减）
     - `_apply_hotspots(hotspots, plates, grid)` — 热点火山链
     - `_hydraulic_erosion(grid, precipitation)` — 水力侵蚀（可选简化）
     - `_thermal_erosion(grid, slope_threshold)` — 热扩散平滑

2. **新建 `script/hotspot.gd`** — `class_name Hotspot extends RefCounted`
   - 字段：`position: Vector3`、`strength: float`、`decay_time: float`
   - `init_hotspots(seed, count) -> Array[Hotspot]`

3. **修改 [script/planet_demo.gd](../script/planet_demo.gd)**
   - `_build_terrain_mesh()` 改为消费 `TerrainGenerator.generate()` 后的 `grid.elevations`
   - 顶点颜色保留双模式（板块色 / 高程色），高程色用更精细的渐变（深海→浅海→平原→丘陵→山地→雪山）

4. **修改 [script/plate_tectonics.gd](../script/plate_tectonics.gd)**
   - 删除/替换 `_compute_terrain()` 与 `_calc_boundary_effect()`（被 `TerrainGenerator` 取代）
   - `step(dt)` 中可选每 K 步重算一次地形（实时模式）或仅最终算一次（离线模式）

**验证**：
- 高程范围打印应远大于当前 ±50 范围（典型地球 -10km ~ +8km）；
- 可视化应能看到海沟、岛弧、山脉、洋脊等真实地貌特征。

---

### 阶段 6：验证、调参与可视化增强

**目标**：按报告第九章调参指南验证模型行为，增强可视化与交互。

**任务**：

1. **验证脚本**（新建 `script/validation.gd`）
   - `validate_velocity_distribution()` — 复现 Forsyth & Uyeda 1975：有俯冲边界的板块应更快
   - `validate_wilson_cycle()` — 跟踪边界状态序列完整一周
   - `validate_supercontinent()` — 验证超大陆裂解周期
   - 输出统计报告到控制台或文件

2. **可视化增强**（修改 `planet_demo.gd`）
   - 新增导出：`show_boundaries_by_state: bool`（按 6 态着色边界）
   - 新增导出：`show_velocity_vectors: bool`（绘制板块速度向量）
   - 新增导出：`show_age_map: bool`（按年龄着色）
   - 新增导出：`show_hotspots: bool`

3. **调参面板**（可选，新建 UI）
   - 暴露报告表 6 的关键参数（C_drag、Δρ、folding_ratio、σ_yield 等）
   - 实时调整后重启模拟

4. **关键参数集中化**
   - 新建 `script/plate_constants.gd` — 集中所有物理常量与可调参数
   - 各模块从这一处取值，便于调参

---

## 五、阶段依赖与优先级

```
阶段 0 (数据结构)
  ↓
阶段 1 (力网络) ←─── 必须先于阶段 2
  ↓
阶段 2 (模拟循环) ←─── 必须先于阶段 3
  ↓
阶段 3 (边界状态机) ←─── 必须先于阶段 4
  ↓
阶段 4 (合并/裂解) ←─── 必须先于阶段 5 的造山/裂解部分
  ↓
阶段 5 (地形升级)
  ↓
阶段 6 (验证调参)
```

**建议执行顺序**：严格按 0→1→2→3→4→5→6。每阶段完成后跑一次主场景验证，确保不破坏可视化。

**最小可演示路径**（若资源有限）：0→1→2→5（精简版）— 能看到力驱动板块漂移 + 基础地形，但无威尔逊旋回与合并裂解。

---

## 六、风险与技术备忘

### 6.1 已识别风险

| 风险 | 影响 | 缓解 |
|---|---|---|
| GDScript 线性求解性能 | N=30 稠密 Cholesky 约 64000 运算/步，约 0.1ms，可接受；但若 N>100 会显著变慢 | 先稠密实现，N>100 时切换到 CG 或引入 GDExtension |
| 球面 Voronoi 重分割复杂度 | 每步重分割 O(N²M)，N=板块数 M=格子数 | 用增量更新（仅边界附近像素重判定），不全量重分割 |
| 板块合并/裂解的网格一致性 | 裂解线可能切得不整齐 | 用法向判定归属，容许锯齿；后续可选平滑 |
| 实时模式 Mesh 重建开销 | 360×180 网格 Mesh 重建约 100ms | 实时模式降分辨率到 90×180，或用 RenderingServer 直接更新顶点 |
| 四元数旋转累积误差 | 长时间模拟后 `positions` 不再精确在球面 | 每 K 步归一化 `positions[e] = positions[e].normalized() * radius` |

### 6.2 关键技术选型

- **线性求解**：稠密 Cholesky（N≤40），自实现，不依赖外部库；
- **四元数**：Godot 原生 `Quaternion`，无万向锁；
- **球面距离**：复用 `PlanetMath.angular_distance`；
- **RNG**：保持 `seed`/`seed+k` 分阶段约定，新增阶段用 `seed+3`/`seed+4` 等；
- **物理常量**：集中到 `plate_constants.gd`，SI 单位；
- **时间单位**：内部用年（yr），地形输出用米（m），年龄用 Myr（百万年）。

### 6.3 不做的事

- 不引入 C# / GDExtension（保持纯 GDScript）；
- 不引入 FEM / Stokes 求解（违背力网络模型初衷）；
- 不引入第三方稀疏矩阵库（N≤40 不需要）；
- 不重写 `PlanetGrid` ECS 布局（已合适）；
- 不重写相机与输入系统（已合适）。

---

## 七、阶段产出与验证清单

| 阶段 | 产出文件 | 验证方式 | 完成标志 |
|---|---|---|---|
| 0 | `plate.gd` `boundary.gd` `boundary_graph.gd` `union_find.gd`；改 `planet_grid.gd` | 打印边界数/平均长度 | 边界图与现有边界线可视化一致 |
| 1 | `plate_forces.gd` `linear_solver.gd`；改 `plate_tectonics.gd` | 打印每板块 ω 与受力 | 速度非随机，由力推导；俯冲板块更快 |
| 2 | 改 `plate_tectonics.gd` `planet_demo.gd` | 实时观察板块漂移 | 板块位置随时间变化，Mesh 能跟随更新 |
| 3 | `boundary_state_machine.gd`；完善 `boundary.gd` | 跟踪单边界状态序列 | 威尔逊旋回 6 态完整循环 |
| 4 | `plate_topology.gd`；完善 `plate.gd` | 跟踪 plates.size() 曲线 | 出现超大陆聚合→裂解周期 |
| 5 | `terrain_generator.gd` `hotspot.gd`；改 `planet_demo.gd` | 高程范围 + 可视化 | 出现海沟/岛弧/山脉/洋脊/热点链 |
| 6 | `validation.gd` `plate_constants.gd`；改 `planet_demo.gd` | 3 项验证脚本通过 | 模型行为符合报告调参指南 |

---

## 八、参考映射

| 报告章节 | 对应实施阶段 | 关键公式/伪代码位置 |
|---|---|---|
| 二、板块初始化 | 阶段 0 | 公式 1 + 表 2 |
| 三、板块运动动力学 | 阶段 1 | 公式 2-8 + 表 3 |
| 四、板块位置推进 | 阶段 2 | 公式 9 + advance_plate 伪代码 |
| 五、边界演化与涌现 | 阶段 3 | 表 4 + 公式 10-11 |
| 六、板块合并与裂解 | 阶段 4 | merge_plates / rift_plate 伪代码 |
| 七、地形生成 | 阶段 5 | 公式 12-14 + 表 5 + generate_terrain 伪代码 |
| 八、完整模拟主循环 | 阶段 2-4 累积 | simulate 伪代码 |
| 九、关键参数与调参 | 阶段 6 | 表 6 |
| 十、数据结构总览 | 阶段 0 | struct Plate / Boundary / PlateSystem |

---

*本计划基于报告目标与当前代码现状制定，执行时如遇 GDScript 性能瓶颈或几何细节问题，可在阶段内调整实现策略，但不应跨阶段提前。*
