class_name LinearSolver
extends RefCounted

## 线性方程组求解器
## 阶段1：稠密 Cholesky 分解（N≤40 时 O(N³) 完全可接受）
## 后续扩展：共轭梯度法（CG）备用

## Cholesky 分解求解 K·x = b
## K 必须对称正定，存为行主序一维数组（长度 n*n）
## b 长度 n，返回 x 长度 n
##
## 算法：
##   1. 分解 K = L·L^T
##   2. 解 L·y = b（前代）
##   3. 解 L^T·x = y（回代）
static func solve_cholesky(p_K: PackedFloat64Array, p_b: PackedFloat64Array, p_n: int) -> PackedFloat64Array:
	var n: int = p_n
	var L := PackedFloat64Array()
	L.resize(n * n)
	L.fill(0.0)

	# ── 分解 K = L·L^T ──
	for i in n:
		for j in range(i + 1):
			var sum: float = p_K[i * n + j]
			for k in j:
				sum -= L[i * n + k] * L[j * n + k]
			if i == j:
				if sum <= 0.0:
					# 不正定，加一个小正数保证可解
					push_warning("LinearSolver: matrix not positive definite at (%d,%d), sum=%.3e" % [i, j, sum])
					L[i * n + j] = 1e-12
				else:
					L[i * n + j] = sqrt(sum)
			else:
				L[i * n + j] = sum / L[j * n + j]

	# ── 前代：解 L·y = b ──
	var y := PackedFloat64Array()
	y.resize(n)
	for i in n:
		var sum: float = p_b[i]
		for j in i:
			sum -= L[i * n + j] * y[j]
		y[i] = sum / L[i * n + i]

	# ── 回代：解 L^T·x = y ──
	var x := PackedFloat64Array()
	x.resize(n)
	for i in range(n - 1, -1, -1):
		var sum: float = y[i]
		for j in range(i + 1, n):
			sum -= L[j * n + i] * x[j]
		x[i] = sum / L[i * n + i]

	return x


## 共轭梯度法（备用，N 较大或稀疏时用）
## 迭代求解 K·x = b（K 对称正定）
## 收敛条件：||r|| < tol 或 iter >= max_iter
static func solve_cg(p_K: PackedFloat64Array, p_b: PackedFloat64Array, p_n: int,
					 p_max_iter: int = 100, p_tol: float = 1e-6) -> PackedFloat64Array:
	var n: int = p_n
	var x := PackedFloat64Array()
	x.resize(n)
	x.fill(0.0)

	# r = b - K·x = b（x=0）
	var r := PackedFloat64Array()
	r.resize(n)
	for i in n:
		r[i] = p_b[i]

	# p = r
	var p := PackedFloat64Array()
	p.resize(n)
	for i in n:
		p[i] = r[i]

	var rs_old: float = _dot(r, r, n)

	if rs_old < p_tol * p_tol:
		return x  # b ≈ 0，直接返回 0

	for iter in p_max_iter:
		# Kp = K·p
		var Kp := _matvec(p_K, p, n)

		# alpha = rs_old / (p·Kp)
		var pKp: float = _dot(p, Kp, n)
		if abs(pKp) < 1e-30:
			break
		var alpha: float = rs_old / pKp

		# x += alpha·p; r -= alpha·Kp
		for i in n:
			x[i] += alpha * p[i]
			r[i] -= alpha * Kp[i]

		var rs_new: float = _dot(r, r, n)
		if rs_new < p_tol * p_tol:
			break

		# p = r + (rs_new/rs_old)·p
		var beta: float = rs_new / rs_old
		for i in n:
			p[i] = r[i] + beta * p[i]

		rs_old = rs_new

	return x


## 内部：向量点积
static func _dot(p_a: PackedFloat64Array, p_b: PackedFloat64Array, p_n: int) -> float:
	var s: float = 0.0
	for i in p_n:
		s += p_a[i] * p_b[i]
	return s


## 内部：矩阵-向量乘积 K·v
static func _matvec(p_K: PackedFloat64Array, p_v: PackedFloat64Array, p_n: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(p_n)
	out.fill(0.0)
	for i in p_n:
		var s: float = 0.0
		for j in p_n:
			s += p_K[i * p_n + j] * p_v[j]
		out[i] = s
	return out
