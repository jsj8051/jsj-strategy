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

No test framework, linter, formatter, or build step is configured.

## Architecture

### Class Hierarchy (all in `res://script/`)

```
RefCounted (scene-tree independent)
  ├── PlanetGrid            — ECS-style flat-array data container for grid cells
  ├── PlateGeneratorRecursive — Recursive great-circle splitting plate generator
  └── PlateTectonics        — Orchestrator: plate generation → properties → terrain

Node (static utility, not instantiated as a scene node)
  └── PlanetMath            — Static math: lat/lon ↔ cartesian, angular distance, sphere mesh

Node3D (scene-dependent)
  ├── planet_demo.gd        — Main entry point: runs tectonics pipeline, builds colored mesh
  ├── planet_sphere.gd      — Simple blue sphere demo (legacy, unused)
  └── camera_orbital.gd     — Orbital camera (mouse-drag rotate, scroll zoom, WASD orbit)
```

### Data Flow (single-pass generation in `_ready()`)

```
planet_demo.gd._ready()
  └── PlateTectonics.initialize(radius, height_res, width_res, num_plates, seed)
        ├── _generate_plates()
        │     └── PlateGeneratorRecursive.split_plates(grid, target_count) -> Dict
        ├── _assign_plate_properties()
        │     └── random angular velocity (axis + rate) + crust type (~30% continental)
        └── _compute_terrain()
              └── per-cell: seed noise + neighbor boundary checks →
                  uplift/subsidence based on convergence type & crust pair
  └── _build_terrain_mesh()
        └── SurfaceTool → vertex-colored ArrayMesh
  └── _draw_boundaries()         (optional)
        └── ImmediateMesh → plate boundary lines
```

### Grid Data Model (`PlanetGrid`)

The sphere is a `height × width` lat/long grid stored in flat `Packed*Array` arrays:
- `plates` (PackedInt32Array) — which plate each cell belongs to
- `crusts` (PackedByteArray) — OCEANIC or CONTINENTAL
- `elevations` (PackedFloat32Array) — computed terrain height
- `positions` (PackedVector3Array) — 3D point on sphere

Entity indexing: `entity(lat, lon)` → flat index; `coords(e)` → (lat, lon). Neighbor lookups handle longitude wrapping and pole singularity (north/south neighbors clamped).

### Scenes (only one active)

- **`planet_view.tscn`** — main scene: `World (Node3D)` → `Planet (planet_demo.gd)`, `Camera3D (camera_orbital.gd)`, `DirectionalLight3D`
- `planet.tscn` — legacy, unused (Node2D root with Node3D child)
- `planet_scene.tscn` — legacy, unused (empty)

### Coding Conventions

- **Files**: snake_case (`plate_tectonics.gd`)
- **Classes**: PascalCase (`class_name PlateTectonics`)
- **Parameters**: `p_` prefix to avoid shadowing members
- **Private members**: `_` prefix on member vars and private methods (`_phi`, `_generate_plates`)
- **Types**: explicit type annotations on all variables and return types
- **Self**: omitted (GDScript convention)
- **RNG**: deterministically seeded with `seed`, `seed+1`, `seed+2` across pipeline stages

### Key Design Decisions

- **RefCounted composition** over Node inheritance for core logic — `PlanetGrid`, `PlateTectonics`, `PlateGeneratorRecursive` are scene-tree independent
- **Single-pass generation** — no `_process()`, no simulation loop; entire planet computed in `_ready()`
- **Recursive splitting** for plate generation (not Fibonacci+Voronoi as earlier design docs describe). Larger plates split preferentially via weighted random selection, creating power-law size distribution
- **Vertex coloring** using `StandardMaterial3D` with `vertex_color_use_as_albedo = true` and `SHADING_MODE_UNSHADED` — no textures

### What's Not Implemented (per design docs)

- Step-by-step simulation (`step(delta_time)`)
- Plate splitting under stress
- Elevation export
- Post-processing (erosion, sedimentation, noise layering)
- Any game/strategy mechanics

## Development Notes

- **Seed-driven**: `random_seed` export on `planet_demo.gd` controls all RNG (plate generation, velocities, noise). Changing it regenerates the entire planet.
- **Visualization toggles**: `color_by_plate` (color: golden-angle hue per plate) vs elevation gradient; `show_plate_boundaries` (black line overlay).
- **Tunable exports**: `radius` (default 30), `height_res` (180), `width_res` (360), `num_plates` (12).
- **Boundary terrain rules** in `plate_tectonics.gd._calc_boundary_effect()`:
  - Continental-Continental: strong uplift (×2)
  - Continental-Oceanic: moderate uplift
  - Oceanic-Continental: subsidence/trench
  - Oceanic-Oceanic: moderate uplift
  - Divergent: rifting (negative) or mid-ocean ridge (positive)
