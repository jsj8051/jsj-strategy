# 板块构造地形生成系统设计

> **⚠️ 本 spec 已过时** — 实际实现改用 `PlateGeneratorRecursive`（递归分割）替代 Fibonacci+Voronoi，且地壳类型已改为统一 `PRIMORDIAL`。参考新 spec: `2025-07-21-primordial-crust-system.md`

## 概述

抛弃原有的地幔热扩散模拟，改用纯数学方式直接生成初始板块，通过板块边界相互作用一次计算出构造地形。

## 管线

```
Fibonacci 撒种 → Voronoi 分板 → 赋速度&地壳类型 → 边界地形计算 → 输出
    一次           一次             一次                一次          数组
```

## 模块设计

### `PlateTectonics` 类

继承 `RefCounted`，独立可复用，不依赖场景树。

#### 输入参数

```
radius: float          # 星球半径
height: int            # 纬度网格数
width: int             # 经度网格数
num_plates: int        # 板块数量（默认 12）
seed: int              # 随机种子
```

#### 内部数据

```
plate_id[height][width]           → 每个格子所属板块编号 (int)
crust_type[height][width]         → 每个格子地壳类型 (enum: OCEANIC/CONTINENTAL)
elevation[height][width]          → 地形高度 (float)
plate_centers[num_plates]         → 各板块种子球面坐标 (Vector3)
plate_angular_vel[num_plates]     → 各板块角速度向量 (Vector3)
plate_crust_type[num_plates]      → 各板块地壳类型
```

#### 步骤

##### 1. `generate_plates()`

- 用 Fibonacci 球体算法在球面上均匀撒 `num_plates` 个种子点
- Voronoi 分配：遍历所有格子，计算到各种子点的球面角度距离，归入最近种子
- 输出：`plate_id[][]` 和 `plate_centers[]`

##### 2. `assign_plate_properties()`

- 为每个板块随机生成角速度向量 ω（旋转轴方向随机，速率可调）
- 为每个板块随机分配地壳类型（大陆/海洋），大陆板块比例 ~30%
- 根据板块 ID 填充 `crust_type[][]`

##### 3. `compute_terrain()`

- 为每个格子计算一个基础高度（小幅度随机噪声，表示地壳基准面）
- 遍历所有格子，检查其 4 邻域（上下左右，沿用现有 `get_neighbors` 逻辑）：
  - 若邻居同板块 → 跳过
  - 若邻居不同板块 → 计算边界类型：
    - **汇聚（convergent）**：相对速度在边界法线方向的分量 > 阈值
      - 大陆-大陆：双方各加 high（造山，喜马拉雅式）
      - 海洋-大陆：大陆侧加 medium（火山弧），海洋侧减 low（海沟）
      - 海洋-海洋：双方加 low-medium（岛弧）
    - **分离（divergent）**：相对速度在边界法线方向的分量 < 负阈值
      - 大陆-大陆：减 medium（裂谷）
      - 海洋-海洋：加 low（洋中脊）
      - 大陆-海洋：不变
    - **转换（transform）**：其余情况，地形不变
  - 地形贡献量 = 相对运动强度 × 系数，随距边界距离衰减
- 输出：`elevation[][]`

#### 被移除的旧代码

以下代码不再使用，将被删除：
- `PlanetData.mantle_temp` 及其相关初始化逻辑
- `PlanetData.simulate_heat_flow()`
- `PlanetData.hot_seeds` / `cold_seeds`
- `PlanetData.assign_territories()`
- `PlanetData.generate_plate_boundaries()` 及其辅助方法
- `PlanetData.diffuse()` 及双缓冲相关成员
- `planet_demo.gd` 中的热力图可视化逻辑

#### 文件变更总结

| 文件 | 操作 |
|------|------|
| `script/planet_data.gd` | **删除**（被 `PlateTectonics` 完全替代） |
| `script/planet_demo.gd` | **删除**（旧的演示逻辑不再适用） |
| `script/planet_math.gd` | **保留**（经纬度 ↔ 坐标转换工具函数） |
| `script/camera_orbital.gd` | **保留**（摄像机控制，无关） |
| `script/planet_sphere.gd` | **保留**（球体网格显示，无关） |
| `script/plate_tectonics.gd` | **新建**（核心模块，替代 PlanetData） |
| `script/planet_view.gd` | **新建**（可视化演示，替代 planet_demo） |

`PlanetData.get_neighbors()` 等工具方法会在新建的 `PlateTectonics` 类中重新实现，不再依赖旧代码。

## 边界情况处理

- **极地畸变**：经纬网格在极点附近格子极小，计算球面角度距离时使用三维坐标而非经纬度，避免极点处失真
- **板块数 < 3**：强制至少 3 个板块，否则无法形成有意义的边界
- **海洋板块碰撞**：两个海洋板块汇聚产生岛弧链（而不是高山）
- **转换断层不做地形变化**：但在 `plate_id` 边界上标记为断层线，可供后续可视化

## 未来扩展预留

设计预留以下扩展点：
- 步进计算接口：`step(delta_time)` — 当前一步到位，后续可改为多步累积
- 板块分裂接口：大板块在应力下可分裂成小块
- 导出接口：输出 `elevation` 为灰度图
- 后处理管线：侵蚀、沉积、噪声细节叠加

## 性能

- 种子生成：O(num_plates)
- Voronoi 分配：O(height × width × num_plates)，180×360×12 ≈ 78万次距离计算
- 地形计算：O(height × width × neighbors)，180×360×4 ≈ 26万次边界判断
- 总计：**毫秒级完成**
