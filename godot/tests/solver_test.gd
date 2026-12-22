extends SceneTree
## Regression checks for the GDScript solver against the JavaScript reference
## counts, and a look at the deal pack. Exits 0 when everything passes.
## Run: godot --headless --path . --script res://tests/solver_test.gd

var failed := 0


func _init() -> void:
	create_timer(480.0).timeout.connect(func() -> void: quit(3))
	_run()


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", name, " — " + detail if detail != "" else ""])


func _run() -> void:
	# orientation counts
	var expected := {"F": 8, "I": 2, "L": 8, "N": 8, "P": 8, "T": 4, "U": 4, "V": 4, "W": 4, "X": 1, "Y": 8, "Z": 4, "B": 2}
	for nm in expected:
		check("orientations %s" % nm, ReefSolver.orientations(ReefSolver.SHAPES[nm]).size() == expected[nm])

	# known layout counts
	var rect := []
	for i in 5:
		rect.append("#######")
	var organic := [".####....", "#######..", "#########", ".########", ".#######.", "..####..."]
	var cases := [
		["7x5 LNUVYZ strict", rect, ["L", "N", "U", "V", "Y", "Z"], "strict", 4332],
		["reef LNPUVYZ strict", organic, ["L", "N", "P", "U", "V", "Y", "Z"], "strict", 12385],
	]
	for c in cases:
		print("counting %s ..." % c[0])
		var reef := ReefSolver.Reef.new(c[1])
		var t := Time.get_ticks_msec()
		var res := ReefSolver.search(reef, c[2], {"first": false, "rule": c[3]})
		var ms := Time.get_ticks_msec() - t
		print("     %s: %d nodes in %d ms (%.0f nodes/s)" % [c[0], res.nodes, ms, 1000.0 * res.nodes / maxf(1.0, ms)])
		check(c[0], res.count == c[4] and not res.stopped, "got %d, want %d" % [res.count, c[4]])

	# a reported solution covers the reef with the named shapes and legal holes
	var reef2 := ReefSolver.Reef.new(organic)
	var names := ["L", "N", "P", "U", "V", "Y", "Z"]
	var first := ReefSolver.search(reef2, names, {"first": true})
	var bad := 0
	var grid := {}
	for r in organic.size():
		for c in organic[r].length():
			if organic[r][c] == "#":
				grid[Vector2i(c, r)] = "."
	for mv in first.solution:
		if mv.has("fish"):
			for c in mv.fish_cells:
				if grid[c] != ".":
					bad += 1
				grid[c] = "()"
		else:
			var canon := func(cells: Array) -> String:
				return ReefSolver._key(ReefSolver.norm(cells))
			var oris := []
			for o in ReefSolver.orientations(ReefSolver.SHAPES[names[mv.piece]]):
				oris.append(canon.call(o))
			if not oris.has(canon.call(mv.cells)):
				bad += 1
			for c in mv.cells:
				if grid[c] != ".":
					bad += 1
				grid[c] = names[mv.piece]
	var schools := []  # cells of each fish's hole
	for mv in first.solution:
		if mv.has("fish"):
			schools.append(mv.fish_cells)
	for a in schools.size():  # no two fish touch, big or small
		for b in schools.size():
			if a == b:
				continue
			for h in schools[a]:
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						if (dx != 0 or dy != 0) and schools[b].has(h + Vector2i(dx, dy)):
							bad += 1
	for p in grid:
		if grid[p] == ".":
			bad += 1
	check("first solution is valid (0 problems)", bad == 0, str(bad))
	check("fish count on reef", schools.size() == 4, str(schools.size()))

	# search from a partly placed position continues, and a doomed state has none
	var rect_reef := ReefSolver.Reef.new(rect)
	var six := ["L", "N", "P", "U", "V", "Y"]
	var full: Array = ReefSolver.search(rect_reef, six, {"first": true}).solution.filter(func(mv) -> bool: return mv.has("piece"))
	var state := []
	for i in 3:
		state.append({"piece": full[i].piece, "cells": full[i].cells})
	var cont := ReefSolver.search(rect_reef, six, {"first": true, "state": state})
	check("continuation found from 3 placed pieces", cont.solution.size() > 0)
	var five_i := ["I", "I", "I", "I", "I"]
	var pocket := []
	for p in 5:
		pocket.append({"piece": p, "cells": [Vector2i(1, p), Vector2i(2, p), Vector2i(3, p), Vector2i(4, p), Vector2i(5, p)]})
	var doomed := ReefSolver.search(rect_reef, five_i, {"first": false, "state": pocket})
	check("doomed state has no solution", doomed.count == 0 and not doomed.stopped)
	var capped := ReefSolver.search(rect_reef, six, {"first": false, "cap": 100})
	check("cap stops the count", capped.count == 100 and capped.stopped)

	# a big fish takes two touching squares among the holes
	var mixed := ReefSolver.search(rect_reef, six, {"first": false, "big": 1})
	print("     7x5 with one big fish: %d nodes" % mixed.nodes)
	check("7x5 with three small fish and one big fish gives 93832", mixed.count == 93832 and not mixed.stopped, str(mixed.count))
	var mfirst := ReefSolver.search(rect_reef, six, {"first": true, "big": 1})
	var singles := 0
	var bigs := 0
	for mv in mfirst.solution:
		if mv.has("fish"):
			if mv.big:
				bigs += 1
				if mv.fish_cells.size() != 2:
					bigs += 10
			else:
				singles += 1
	check("a mixed solution holds three small fish and one big fish", singles == 3 and bigs == 1, "%d small %d big" % [singles, bigs])

	# the deal pack loads, wraps, and every sampled deal can be solved
	var deals := ReefDeals.new()
	var keys: int = deals.data.deals.size() if deals.data.has("deals") else 0
	check("deal pack holds 2400 deals", keys == 2400, str(keys))
	var d1 := deals.get_deal(1, 7)
	var d2 := deals.get_deal(301, 7)
	check("reef numbers wrap around the pack", d1.rows == d2.rows and d1.pieces == d2.pieces and d2.level == 301)
	check("schedule: reef 1 has 3 fish, reef 4 has 4, reef 22 has 8, never fewer than 3", ReefDeals.fish_for_level(1) == 3 and ReefDeals.fish_for_level(4) == 4 and ReefDeals.fish_for_level(22) == 8 and ReefDeals.FISH_MIN == 3)
	check("tangs per reef: none at one fish, one at 2 to 4, two at 5 to 6, three from 7", deals.get_deal(1, 1).big == 0 and deals.get_deal(1, 3).big == 1 and deals.get_deal(1, 4).big == 1 and deals.get_deal(1, 5).big == 2 and deals.get_deal(1, 6).big == 2 and d1.big == 3 and deals.get_deal(1, 8).big == 3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var unsolved := 0
	var wrong := 0
	var slowest := 0
	for i in 30:
		var lv := rng.randi_range(1, 300)
		var fish := rng.randi_range(1, 8)
		var d := deals.get_deal(lv, fish)
		var r := ReefSolver.Reef.new(d.rows)
		var area := 0
		for nm in d.pieces:
			area += ReefSolver.SHAPES[nm].size()
		if r.n != area + fish + d.big or d.big != ReefDeals.big_for(fish):
			wrong += 1
		var t2 := Time.get_ticks_msec()
		var sol := ReefSolver.search(r, d.pieces, {"first": true, "budget_ms": 8000, "big": d.big})
		slowest = maxi(slowest, Time.get_ticks_msec() - t2)
		if sol.solution.is_empty():
			unsolved += 1
	check("30 sampled deals have the right area", wrong == 0, str(wrong))
	check("30 sampled deals each solve within 8 s", unsolved == 0, str(unsolved))
	print("     slowest sampled deal %d ms" % slowest)

	print("REEF-SOLVER %s" % ("FAILED" if failed > 0 else "passed"))
	quit(1 if failed > 0 else 0)
