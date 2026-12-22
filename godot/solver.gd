class_name ReefSolver
extends RefCounted
## Exact-cover search for coral pieces and fish holes on a reef, ported from
## solver.js. Deals are precomputed by tools/make-deals.mjs; this only searches.
## Cells are Vector2i(x = column, y = row).

const SHAPES := {
	"F": [Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2)],
	"I": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)],
	"L": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3), Vector2i(1, 3)],
	"N": [Vector2i(2, 0), Vector2i(3, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	"P": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2)],
	"T": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(1, 2)],
	"U": [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	"V": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2)],
	"W": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)],
	"X": [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(1, 2)],
	"Y": [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2), Vector2i(1, 3)],
	"Z": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)],
	"B": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
}


## A reef: rows of '#' (reef) and '.' (open water), cells indexed row-major.
class Reef:
	var nr: int
	var nc: int
	var rows: PackedStringArray
	var index: PackedInt32Array
	var cells: Array[Vector2i] = []
	var n: int
	var nb4: Array[PackedInt32Array] = []
	var nb8: Array[PackedInt32Array] = []

	func _init(p_rows: Array) -> void:
		for r in p_rows:
			rows.append(String(r))
		nr = rows.size()
		nc = 0
		for r in nr:
			nc = maxi(nc, rows[r].length())
		index.resize(nr * nc)
		index.fill(-1)
		for r in nr:
			for c in nc:
				if c < rows[r].length() and rows[r][c] == "#":
					index[r * nc + c] = cells.size()
					cells.append(Vector2i(c, r))
		n = cells.size()
		for i in n:
			var four := PackedInt32Array()
			var eight := PackedInt32Array()
			var p := cells[i]
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var j := at(p.x + d.x, p.y + d.y)
				if j >= 0:
					four.append(j)
			for d in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
				var j := at(p.x + d.x, p.y + d.y)
				if j >= 0:
					eight.append(j)
			eight.append_array(four)
			nb4.append(four)
			nb8.append(eight)

	func at(x: int, y: int) -> int:
		if x < 0 or y < 0 or x >= nc or y >= nr:
			return -1
		return index[y * nc + x]


static func norm(cells: Array) -> Array[Vector2i]:
	var mx := 1 << 30
	var my := 1 << 30
	for c in cells:
		mx = mini(mx, c.x)
		my = mini(my, c.y)
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(Vector2i(c.x - mx, c.y - my))
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out


## Rotate clockwise: (row, col) -> (col, -row).
static func rotate_cw(cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(Vector2i(-c.y, c.x))
	return norm(out)


## Mirror left to right.
static func flip_h(cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(Vector2i(-c.x, c.y))
	return norm(out)


static func _key(cells: Array) -> String:
	var parts := PackedStringArray()
	for c in cells:
		parts.append("%d,%d" % [c.x, c.y])
	return ",".join(parts)


static func orientations(cells: Array) -> Array:
	var seen := {}
	var cur := norm(cells)
	for f in 2:
		for i in 4:
			var k := _key(cur)
			if not seen.has(k):
				seen[k] = cur
			cur = rotate_cw(cur)
		cur = flip_h(cur)
	return seen.values()


static func dims(cells: Array) -> Vector2i:
	var mx := 0
	var my := 0
	for c in cells:
		mx = maxi(mx, c.x)
		my = maxi(my, c.y)
	return Vector2i(mx + 1, my + 1)


## Everything the recursive search touches, so a search is safe to run on a
## worker thread: no shared state. The coral are pieces; the fish are pieces
## too, ones that leave holes (a "single" one square, a "big" two).
class Ctx:
	var reef: Reef
	var oris: Array = []
	var areas := PackedInt32Array()
	var is_hole := PackedByteArray()
	var kind := PackedStringArray()
	var nb: Array = []
	var occ := PackedInt32Array()  # -1 empty, -2 hole, >= 0 coral piece
	var used := PackedByteArray()
	var stamp := PackedInt32Array()
	var stamp_id := 0
	var queue := PackedInt32Array()
	var deadline_ms := -1
	var cap := -1
	var first_only := true
	var count := 0
	var nodes := 0
	var stopped := false
	var solution: Array = []
	var trail: Array = []


## A pocket no remaining coral piece fits in must be all holes, and holes may
## not touch: it can hold one single fish, or one big fish in a pair.
static func _stranded(ctx: Ctx) -> bool:
	var smallest := 1 << 30
	var has_single := false
	var has_big := false
	for p in ctx.areas.size():
		if ctx.used[p] == 1:
			continue
		if ctx.is_hole[p] == 0:
			if ctx.areas[p] < smallest:
				smallest = ctx.areas[p]
		elif ctx.kind[p] == "single":
			has_single = true
		else:
			has_big = true
	ctx.stamp_id += 1
	for s in ctx.reef.n:
		if ctx.occ[s] != -1 or ctx.stamp[s] == ctx.stamp_id:
			continue
		var head := 0
		var tail := 0
		var size := 0
		ctx.queue[tail] = s
		tail += 1
		ctx.stamp[s] = ctx.stamp_id
		while head < tail:
			var i: int = ctx.queue[head]
			head += 1
			size += 1
			for j in ctx.reef.nb4[i]:
				if ctx.occ[j] == -1 and ctx.stamp[j] != ctx.stamp_id:
					ctx.stamp[j] = ctx.stamp_id
					ctx.queue[tail] = j
					tail += 1
		if size < smallest and not ((size == 1 and has_single) or (size == 2 and has_big)):
			return true
	return false


## A new hole may not touch an existing one; the later one of a touching pair
## always sees the first, so checking earlier holes is complete.
static func _touches_hole(ctx: Ctx, cells: PackedInt32Array) -> bool:
	for idx in cells:
		for j in ctx.nb[idx]:
			if ctx.occ[j] == -2:
				return true
	return false


## Always resolve the lowest undecided cell, with an unused piece over it, so
## every layout is reached exactly once.
static func _dfs(ctx: Ctx) -> void:
	ctx.nodes += 1
	if (ctx.nodes & 2047) == 0 and ctx.deadline_ms >= 0 and Time.get_ticks_msec() > ctx.deadline_ms:
		ctx.stopped = true
		return
	if ctx.cap >= 0 and ctx.count >= ctx.cap:
		ctx.stopped = true
		return
	var low := -1
	for i in ctx.reef.n:
		if ctx.occ[i] == -1:
			low = i
			break
	if low < 0:
		ctx.count += 1
		if ctx.first_only:
			ctx.solution = ctx.trail.duplicate()
			ctx.stopped = true
		return
	if _stranded(ctx):
		return
	var base := ctx.reef.cells[low]
	for p in ctx.oris.size():
		if ctx.used[p] == 1:
			continue
		# identical fish go in order (the lowest hole first), so a layout is
		# never counted once per fish
		if ctx.is_hole[p] == 1 and p > 0 and ctx.is_hole[p - 1] == 1 and ctx.kind[p] == ctx.kind[p - 1] and ctx.used[p - 1] == 0:
			continue
		for o in ctx.oris[p]:
			for k in o.size():
				var x0: int = base.x - o[k].x
				var y0: int = base.y - o[k].y
				var fits := true
				var cells := PackedInt32Array()
				for m in o.size():
					var idx := ctx.reef.at(x0 + o[m].x, y0 + o[m].y)
					if idx < 0 or ctx.occ[idx] != -1:
						fits = false
						break
					cells.append(idx)
				if not fits:
					continue
				if ctx.is_hole[p] == 1 and _touches_hole(ctx, cells):
					continue
				for idx in cells:
					ctx.occ[idx] = -2 if ctx.is_hole[p] == 1 else p
				ctx.used[p] = 1
				ctx.trail.append([p, cells])
				_dfs(ctx)
				ctx.trail.pop_back()
				ctx.used[p] = 0
				for idx in cells:
					ctx.occ[idx] = -1
				if ctx.stopped:
					return


## Search a reef for layouts of the named pieces, leaving the rest as fish
## holes: `big` fish of two touching squares and one single fish per other
## square. opts: first (bool, default true), cap (int, -1 = none), budget_ms
## (int, -1 = none), rule ("strict" or "loose"), big (int), fish (hole squares,
## default reef cells minus piece area), state (coral pieces already placed:
## [{piece: int, cells: Array[Vector2i]}]).
## Returns {count, nodes, stopped, fish_total, big, solution}; a solution is
## the list of moves that complete the board from `state`, a hole move being
## {fish: first cell, fish_cells: all cells, big: bool}.
static func search(reef: Reef, names: Array, opts := {}) -> Dictionary:
	var ctx := Ctx.new()
	ctx.reef = reef
	ctx.nb = reef.nb8 if String(opts.get("rule", "strict")) == "strict" else reef.nb4
	var total := 0
	for nm in names:
		var shape: Array = SHAPES[String(nm)]
		ctx.oris.append(orientations(shape))
		ctx.areas.append(shape.size())
		ctx.is_hole.append(0)
		ctx.kind.append("coral")
		total += shape.size()
	var big := int(opts.get("big", 0))
	var hole_squares := int(opts.get("fish", reef.n - total))
	if hole_squares < 0 or 2 * big > hole_squares:
		push_error("pieces and fish do not fill the reef")
		return {"count": 0, "nodes": 0, "stopped": true, "fish_total": hole_squares, "big": big, "solution": []}
	var domino := [Vector2i(0, 0), Vector2i(1, 0)]
	for i in hole_squares - 2 * big:
		ctx.oris.append([[Vector2i.ZERO]])
		ctx.areas.append(1)
		ctx.is_hole.append(1)
		ctx.kind.append("single")
	for i in big:
		ctx.oris.append(orientations(domino))
		ctx.areas.append(2)
		ctx.is_hole.append(1)
		ctx.kind.append("big")
	ctx.first_only = bool(opts.get("first", true))
	ctx.cap = int(opts.get("cap", -1))
	var budget := int(opts.get("budget_ms", -1))
	ctx.deadline_ms = Time.get_ticks_msec() + budget if budget >= 0 else -1
	var n := reef.n
	ctx.occ.resize(n)
	ctx.occ.fill(-1)
	ctx.used.resize(ctx.oris.size())
	ctx.stamp.resize(n)
	ctx.queue.resize(n)
	for pl in opts.get("state", []):
		ctx.used[int(pl.piece)] = 1
		for c in pl.cells:
			var i := reef.at(c.x, c.y)
			if i < 0 or ctx.occ[i] >= 0:
				push_error("invalid starting state")
				return {"count": 0, "nodes": 0, "stopped": true, "fish_total": hole_squares, "big": big, "solution": []}
			ctx.occ[i] = int(pl.piece)
	_dfs(ctx)
	var solution := []
	for mv in ctx.solution:
		var cells: Array[Vector2i] = []
		for i in mv[1]:
			cells.append(reef.cells[i])
		if ctx.is_hole[mv[0]] == 1:
			solution.append({"fish": cells[0], "fish_cells": cells, "big": ctx.kind[mv[0]] == "big"})
		else:
			solution.append({"piece": int(mv[0]), "cells": cells})
	return {"count": ctx.count, "nodes": ctx.nodes, "stopped": ctx.stopped, "fish_total": hole_squares, "big": big, "solution": solution}
