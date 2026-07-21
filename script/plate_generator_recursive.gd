class_name PlateGeneratorRecursive
extends RefCounted

## 递归断裂法板块生成器
##
## 从整个球面（1个板块）开始，用大圆弧反复切割。
## 每次选一个板块，穿过其质心画一条大圆弧切成两块。
## 大板块更可能被选中切割，产生大小不一的自然分布。

func generate(grid, num_plates: int, seed: int) -> Dictionary:
	## 返回 { actual_count, plate_centers, plate_weights }
	var rng = RandomNumberGenerator.new()
	rng.seed = seed

	var total_cells: int = grid.height * grid.width
	var plate_sizes: Array[int] = [total_cells]
	var active_plates: Array[int] = [0]
	var next_id: int = 1
	var max_attempts: int = 30

	while next_id < num_plates and active_plates.size() > 0:
		# 按大小加权随机选板块
		var total_size: int = 0
		for pid in active_plates:
			total_size += plate_sizes[pid]

		var roll: float = rng.randf() * total_size
		var cumulative: int = 0
		var target_id: int = active_plates[0]
		for pid in active_plates:
			cumulative += plate_sizes[pid]
			if roll <= cumulative:
				target_id = pid
				break

		# 质心
		var centroid: Vector3 = grid.plate_centroid(target_id)
		if centroid.length_squared() < 0.1:
			active_plates.erase(target_id)
			continue

		# 随机大圆弧切割
		var split_ok: bool = false
		for _attempt in max_attempts:
			var rand_dir: Vector3 = Vector3(
				rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5
			).normalized()
			var normal: Vector3 = centroid.cross(rand_dir).normalized()
			if normal.length_squared() < 0.001:
				continue

			var side_a: int = 0
			var side_b: int = 0

			# 遍历全部格子，但只统计目标板块
			for e in grid.plates.size():
				if grid.plates[e] == target_id:
					if grid.positions[e].dot(normal) > 0:
						side_a += 1
					else:
						side_b += 1

			if side_a > 0 and side_b > 0:
				var new_id: int = next_id
				next_id += 1

				for e in grid.plates.size():
					if grid.plates[e] == target_id:
						if grid.positions[e].dot(normal) > 0:
							grid.plates[e] = new_id

				plate_sizes[target_id] = side_b
				plate_sizes.append(side_a)
				active_plates.append(new_id)
				if not active_plates.has(target_id):
					active_plates.append(target_id)
				split_ok = true
				break

		if not split_ok:
			active_plates.erase(target_id)

	# 输出
	var plate_centers: Array = []
	var plate_weights: Array = []
	for pid in next_id:
		plate_weights.append(float(plate_sizes[pid]) / float(total_cells))
		plate_centers.append(grid.plate_centroid(pid))

	return {
		"actual_count": next_id,
		"plate_centers": plate_centers,
		"plate_weights": plate_weights
	}
