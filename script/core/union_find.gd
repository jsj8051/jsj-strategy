class_name UnionFind
extends RefCounted

## 并查集（Union-Find / Disjoint Set Union）
## 用于管理板块连通性，O(α(N)) 近常数复杂度
## 阶段4的板块合并检测会用到

var _parent: PackedInt32Array
var _rank: PackedByteArray


func _init(p_size: int = 0) -> void:
	reset(p_size)


## 重置并查集，每个元素初始为独立集合
func reset(p_size: int) -> void:
	_parent.resize(p_size)
	_rank.resize(p_size)
	for i in p_size:
		_parent[i] = i
		_rank[i] = 0


## 查找根节点（带路径压缩）
func find(p_x: int) -> int:
	var root: int = p_x
	while _parent[root] != root:
		root = _parent[root]
	# 路径压缩：把路径上所有节点直接挂到 root
	while _parent[p_x] != root:
		var next: int = _parent[p_x]
		_parent[p_x] = root
		p_x = next
	return root


## 合并两个集合（按秩合并），返回合并后的根
func union(p_x: int, p_y: int) -> int:
	var rx: int = find(p_x)
	var ry: int = find(p_y)
	if rx == ry:
		return rx
	# 按秩合并：小树挂到大树下
	if _rank[rx] < _rank[ry]:
		var tmp: int = rx
		rx = ry
		ry = tmp
	_parent[ry] = rx
	if _rank[rx] == _rank[ry]:
		_rank[rx] += 1
	return rx


## 判断两个元素是否在同一集合
func connected(p_x: int, p_y: int) -> bool:
	return find(p_x) == find(p_y)


## 元素总数
func size() -> int:
	return _parent.size()
