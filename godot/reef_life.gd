class_name ReefLife
extends RefCounted
## The fish of one reef: who is still searching the strip, who is on the way
## to a home, who is home, and the bubbles the settled ones blow. One of the
## fish may be big (a blue tang) and need two touching squares.

var game: Control
var fishes: Array = []
var bubbles: Array = []
var homes := {}  # home key -> true, as last seen sealed
var clock := 0.0
var next_bubble := 1.5
var strip_scale := 1.0  # fish in the strip shrink when it is crowded
const LANE_GAP := 2.0  # canvas px between the lane boxes of two fish of one row
const TAIL_REACH := 0.84  # a fish's tail reaches this share of its body length behind its middle
const TAIL_LINE := 1.3  # and its outline this much further


## Height of a fish as drawn (CoralDraw.fish_ex draws it 0.6 as tall as long,
## plus its outline).
static func fish_height(length: float) -> float:
	return 0.6 * length + 4.0


## Length of a fish in the strip before any shrinking. A tang is as long as
## lets a second row of tangs swim under the first with a gap between them.
func strip_full(f: ReefFish) -> float:
	if not f.big:
		return 62.0
	var full := 104.0
	if game.school != null:
		var h: float = maxf(game.school.size.y, game.school.custom_minimum_size.y)
		full = minf(full, (h / 2.0 - 7.0 - 4.0) / 0.6)  # a 12 px gap between the rows, a 1 px edge above and below
	return full


## Room a fish takes across the strip: a box as long as its whole body with
## its tail, on either side of its middle, since it may face and swim either
## way. Inside its box a fish never touches the fish next to it, tail included.
## The width a row has to spare is shared out as room to swim.
func strip_room(f: ReefFish) -> float:
	return 2.0 * (TAIL_REACH * strip_full(f) + TAIL_LINE) + LANE_GAP


## How far a fish's tail reaches behind its middle in the strip.
func tail_reach(f: ReefFish) -> float:
	return TAIL_REACH * strip_size(f) + TAIL_LINE


## Drawn length of a fish in the strip.
func strip_size(f: ReefFish) -> float:
	return strip_full(f) * strip_scale


## Drawn length of a fish on the reef.
func board_size(f: ReefFish) -> float:
	return game.board.cell * (1.72 if f.big else 0.92)


func setup(g: Control) -> void:
	game = g


## A new deal: every fish starts out searching the strip, the tangs first.
func deal(total: int, big: int) -> void:
	fishes.clear()
	bubbles.clear()
	homes.clear()
	for i in big:
		var b := ReefFish.new(0.1 + float(i) * 0.77)
		b.big = true
		fishes.append(b)
	for i in total - big:
		fishes.append(ReefFish.new(0.2 + float(i + big) * 0.77))
	assign_rows()
	layout_lanes()
	for f in fishes:
		f.pos.x = lerpf(f.lane.x, f.lane.y, 0.2 + 0.6 * randf())
		f.facing = 1.0 if randf() < 0.5 else -1.0


## Which fish swims in which of the strip's two rows, fixed for the reef so
## the school does not change rows as fish leave: the split that leaves the
## fuller row the most room. Every split is tried (eight fish at most), and
## when two split the rows equally well the one with fewer tangs down below wins.
func assign_rows() -> void:
	var n := fishes.size()
	var best_mask := 0
	var best_need := INF
	var best_down := n
	for mask in 1 << n:
		var need := [0.0, 0.0]
		var down := 0
		for i in n:
			var f: ReefFish = fishes[i]
			need[mask >> i & 1] += strip_room(f)
			if f.big and mask >> i & 1:
				down += 1
		var fullest: float = maxf(need[0], need[1])
		if fullest < best_need - 0.01 or (fullest < best_need + 0.01 and down < best_down):
			best_need = fullest
			best_down = down
			best_mask = mask
	for i in n:
		fishes[i].row = best_mask >> i & 1


func count(where: int) -> int:
	var n := 0
	for f in fishes:
		if f.where == where:
			n += 1
	return n


func key(cells: Array) -> String:
	var parts := PackedStringArray()
	for c in cells:
		parts.append("%d,%d" % [c.x, c.y])
	parts.sort()
	return ";".join(parts)


## The middle of a home: the square itself, or between a pair.
func home_centre(cells: Array) -> Vector2:
	var sum := Vector2.ZERO
	for c in cells:
		sum += game.board.get_global_transform() * (Vector2(c.x + 0.5, c.y + 0.5) * game.board.cell)
	return sum / cells.size()


## A big fish in an upright pair of squares turns on its side.
func upright(cells: Array) -> bool:
	return cells.size() == 2 and cells[0].x == cells[1].x


## The fish still searching share the strip in two offset rows. Each fish owns
## a box as long as itself with its tail and swims inside it, the boxes of a
## row lie end to end, and the width a row has to spare is shared out as room
## to swim. The rows sit a pixel from the top and bottom edges of the strip,
## so that they are as far apart as the strip is tall and a fish never meets
## one of the other row. The whole school shrinks only if a row cannot hold its
## fish at full size.
func layout_lanes() -> void:
	var strip: Rect2 = game.school.get_global_rect()
	var searching: Array = fishes.filter(func(f) -> bool: return f.where == ReefFish.Where.SCHOOL)
	if searching.is_empty():
		return
	var inner: float = strip.size.x  # a lane box holds its whole fish, so the rows run from edge to edge of the strip
	var need: Array = [0.0, 0.0]  # room a row's fish take across the strip
	var count: Array = [0, 0]
	for f in searching:
		need[f.row] += strip_room(f)
		count[f.row] += 1
	strip_scale = minf(1.0, inner / maxf(1.0, maxf(need[0], need[1])))
	var tallest: Array = [0.0, 0.0]
	for f in searching:
		tallest[f.row] = maxf(tallest[f.row], fish_height(strip_size(f)))
	var present: Array = []
	var used_h := 0.0
	for r in 2:
		if count[r] > 0:
			present.append(r)
			used_h += tallest[r]
	var two: bool = present.size() == 2
	var edge: float = 1.0 if two else (strip.size.y - used_h) / 2.0
	var between: float = strip.size.y - used_h - 2.0 if two else 0.0
	var y: float = strip.position.y + edge
	for r in present:
		var wander: float = maxf(0.0, inner - need[r] * strip_scale) / count[r]
		var x: float = strip.position.x
		for f in searching:
			if f.row != r:
				continue
			var lane_w: float = strip_room(f) * strip_scale + wander
			var reach: float = tail_reach(f)
			# half the gap is kept free at each end of the box, so two fish resting
			# at the facing ends of their lanes, tails toward each other, still do not touch
			f.lane = Vector2(x + reach + LANE_GAP / 2.0, maxf(x + reach, x + lane_w - reach - LANE_GAP / 2.0))
			x += lane_w
			f.base_y = y + tallest[r] / 2.0
			f.pos.x = clampf(f.pos.x, f.lane.x, f.lane.y)
			f.pos.y = f.base_y
		y += tallest[r] + between


## After every change to the reef: a newly sealed home calls a searching fish
## of its size, and a fish whose home changed turns back to the strip.
func sync() -> void:
	var now := {}
	for h in game.analysis.homes:
		now[key(h.cells)] = h
	var strip: Rect2 = game.school.get_global_rect()
	for f in fishes:
		if f.has_home() and not now.has(key(f.holes)):
			f.holes = []
			f.target_where = ReefFish.Where.SCHOOL
			f.go_to(Vector2(lerpf(strip.position.x, strip.end.x, randf()), strip.get_center().y), 0.6)
	var stagger := 0.0
	for k in now:
		var taken := false
		for f in fishes:
			if f.has_home() and key(f.holes) == String(k):
				taken = true
		if taken:
			continue
		var home: Dictionary = now[k]
		for f in fishes:
			var free: bool = not f.has_home() and (f.where == ReefFish.Where.SCHOOL or (f.where == ReefFish.Where.TRAVELLING and f.target_where == ReefFish.Where.SCHOOL))
			if f.big == bool(home.big) and free:
				f.holes = home.cells
				f.target_where = ReefFish.Where.HOME
				f.delay = stagger
				stagger += 0.09
				f.go_to(home_centre(f.holes), 0.75)
				break
	homes = now


func update(delta: float) -> void:
	clock += delta
	layout_lanes()
	for f in fishes:
		match f.where:
			ReefFish.Where.SCHOOL:
				f.update_school(delta)
			ReefFish.Where.TRAVELLING:
				f.update_travel(delta)
			ReefFish.Where.HOME:
				f.update_home(delta, home_centre(f.holes), upright(f.holes))
	next_bubble -= delta
	if next_bubble <= 0.0:
		next_bubble = randf_range(0.5, 1.4)
		var home_fish := fishes.filter(func(f) -> bool: return f.where == ReefFish.Where.HOME)
		if not home_fish.is_empty():
			var f: ReefFish = home_fish[randi() % home_fish.size()]
			bubbles.append({
				"pos": f.pos + Vector2(f.facing * 10.0, -14.0),
				"age": 0.0,
				"life": randf_range(0.9, 1.5),
				"r": randf_range(2.0, 4.5),
				"seed": randf() * TAU,
			})
	var alive: Array = []
	for b in bubbles:
		b.age += delta
		b.pos += Vector2(sin(b.age * 5.0 + float(b.seed)) * 9.0, -34.0) * delta
		if b.age < b.life:
			alive.append(b)
	bubbles = alive
