class_name BoardView
extends Control
## Draws the reef cells, the holes, the settled fish and the coral pieces. On
## a finished reef each piece grows into coral, one after another. Every bit
## of state lives in `game`; this only paints.

const SAND := Color("ecd9a8")
const SAND_LO := Color("dcc08a")
const SAND_EDGE := Color("c9ad74")
const OPEN := Color("a58a57")
const WATER := Color("0d3a5e")
const WATER_HI := Color("2a7fb8")
const BAD := Color("8a2634")
const SOL_HOLE := Color("1d5f8f")  # a hole Cheat shows, brighter than a sealed one
const SOL_RIM := Color("d8f1ff")
const CORAL_START := 1.3  # seconds after the win before the first piece blooms
const CORAL_STAGGER := 0.14
const CORAL_TIME := 1.1

var game: Control
var cell := 64.0
var time := 0.0
var growth := {}  # piece index -> 0..1 coral growth on a finished reef


func setup(g: Control) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_cell(c: float) -> void:
	cell = c
	custom_minimum_size = Vector2(game.reef.nc, game.reef.nr) * cell


func _process(delta: float) -> void:
	time += delta
	if game.life != null and game.won:
		for idx in game.pieces.size():
			var start: float = game.won_clock + CORAL_START + idx * CORAL_STAGGER
			var g := clampf((game.life.clock - start) / CORAL_TIME, 0.0, 1.0)
			if g != growth.get(idx, 0.0):
				growth[idx] = g
	queue_redraw()


func coral_done() -> bool:
	for idx in game.pieces.size():
		if growth.get(idx, 0.0) < 1.0:
			return false
	return true


## The answer Cheat shows, under the pieces on the reef: every piece not
## already in place as an outline in its own colour, and each fish waiting in
## the hole it will take.
func _draw_cheat() -> void:
	var inv := get_global_transform().affine_inverse()
	for mv in game.cheat:
		if mv.has("piece"):
			if game.piece_on_answer(mv.piece, mv.cells):
				continue
			var pc = game.pieces[mv.piece]
			var lo := Vector2i(9999, 9999)
			for c in mv.cells:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			var cells: Array = []
			for c in mv.cells:
				cells.append(c - lo)
			var origin := Vector2(lo.x, lo.y) * cell
			CoralDraw.piece(self, cells, origin, cell, pc.color, 0.4)
			CoralDraw.dashed(self, cells, origin, cell, Color(1, 1, 1, 0.9), 2.0, 7.0)
		else:
			var length: float = cell * (1.72 if mv.big else 0.92)
			var lean: float = -PI / 2.0 if game.life.upright(mv.fish_cells) else 0.0
			CoralDraw.fish_ex(self, inv * game.life.home_centre(mv.fish_cells), length, 0.85, 1.0, lean, 0.0, Vector2.ZERO, 0.2, 1.0, 1 if mv.big else 0)


func _draw() -> void:
	if game == null or game.reef == null:
		return
	var reef: ReefSolver.Reef = game.reef
	var state: PackedStringArray = game.analysis.cell_state
	if state.size() != reef.n:
		return
	var inv := get_global_transform().affine_inverse()
	for i in reef.n:
		var p := reef.cells[i]
		var r := Rect2(Vector2(p.x, p.y) * cell + Vector2(2, 2), Vector2.ONE * (cell - 4.0))
		var st := state[i]
		if game.won and st == "claimed":
			st = "home"
		if game.cheat_holes.has(p) and st != "bad":
			st = "sol"  # a hole the answer leaves: brighter, with a pale rim
		match st:
			"sol":
				var sol := CoralDraw._style(SOL_HOLE, cell, 1.0, 2, SOL_RIM)
				sol.shadow_color = Color(0, 0, 0, 0.45)
				sol.shadow_size = 4
				sol.shadow_offset = Vector2(0, 3)
				draw_style_box(sol, r)
			"home", "claimed":
				var sb := CoralDraw._style(WATER, cell, 1.0, 2, WATER_HI)
				sb.shadow_color = Color(0, 0, 0, 0.45)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 3)
				draw_style_box(sb, r)
			"bad":
				draw_style_box(CoralDraw._style(BAD, cell, 1.0, 3, Color("ff9a9a")), r)
			_:
				var open := st == "open"
				var sb3 := CoralDraw._style(OPEN if open else SAND, cell, 1.0, 2, SAND_EDGE if open else SAND_LO)
				sb3.shadow_color = Color(0, 0, 0, 0.12)
				sb3.shadow_size = 2
				sb3.shadow_offset = Vector2(0, 2)
				draw_style_box(sb3, r)
		if game.hint_cells.has(p):
			var glow := 0.55 + 0.45 * sin(time * 6.0)
			draw_style_box(CoralDraw._style(Color(0, 0, 0, 0), cell, 1.0, 4, Color(1, 0.95, 0.69, glow)), r)
	if not game.cheat.is_empty():
		_draw_cheat()
	for idx in game.pieces.size():
		var pc = game.pieces[idx]
		if pc.placed == null and pc.resting == null:
			continue
		var waiting: bool = pc.placed == null
		var corner: Vector2i = pc.placed if pc.placed != null else pc.resting
		var origin := Vector2(corner.x, corner.y) * cell
		var g: float = growth.get(idx, 0.0) if pc.placed != null else 0.0
		CoralDraw.piece(self, pc.cells, origin, cell, Color("b3364a") if waiting else pc.color, (0.92 if waiting else 1.0) * (1.0 - 0.55 * g))
		if waiting:
			CoralDraw.outline(self, pc.cells, origin, cell, Color(1, 0.5, 0.5, 0.9), 3.0)
		if g > 0.0:
			CoralDraw.coral(self, pc.cells, origin, cell, pc.color, g, time)
		if idx == game.selected or idx == game.hint_piece:
			var a := 0.6 + 0.4 * sin(time * 6.0) if idx == game.hint_piece else 1.0
			CoralDraw.outline(self, pc.cells, origin, cell, Color(1, 0.95, 0.69, a), 4.0)
	if game.life != null:
		for f in game.life.fishes:
			if f.where == ReefFish.Where.HOME:
				CoralDraw.fish_ex(self, inv * f.pos, game.life.board_size(f), 1.0, f.facing, f.lean, f.wag, f.eye, f.speed, 1.0, 1 if f.big else 0)
	var d = game.drag
	if d != null and d.moved and d.idx >= 0:
		var pc2 = game.pieces[d.idx]
		var color: Color = pc2.color if d.valid else Color("9b3446")
		CoralDraw.piece(self, pc2.cells, Vector2(d.x0, d.y0) * cell, cell, color, 0.8)
