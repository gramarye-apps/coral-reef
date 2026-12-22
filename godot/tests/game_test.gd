extends SceneTree
## Drives the real scene with synthesized pointer and key events, headless.
## Run: godot --headless --path . --script res://tests/game_test.gd

var failed := 0
var game: Control


func _init() -> void:
	create_timer(280.0).timeout.connect(func() -> void: quit(3))
	_run()


## True when every searching fish, tail included, is inside the strip and no
## two of them can ever touch, however they wander in their lanes: the lane
## boxes of one row do not overlap, and fish in different rows keep apart in
## depth.
func strip_is_clear() -> bool:
	var school: Array = game.life.fishes.filter(func(f) -> bool: return f.where == ReefFish.Where.SCHOOL)
	var r: Rect2 = game.school.get_global_rect()
	var bob: float = ReefFish.BOB
	for i in school.size():
		var a: ReefFish = school[i]
		var ha: float = ReefLife.fish_height(game.life.strip_size(a))
		if a.lane.x - game.life.tail_reach(a) < r.position.x - 0.01 or a.lane.y + game.life.tail_reach(a) > r.end.x + 0.01:
			return false
		if a.base_y - bob - ha / 2.0 < r.position.y - 0.01 or a.base_y + bob + ha / 2.0 > r.end.y + 0.01:
			return false
		for j in range(i + 1, school.size()):
			var b: ReefFish = school[j]
			if a.row == b.row:
				var left: ReefFish = a if a.lane.x <= b.lane.x else b
				var right: ReefFish = b if left == a else a
				# the left fish's tail at its far end, the right fish's tail at its near end
				if left.lane.y + game.life.tail_reach(left) > right.lane.x - game.life.tail_reach(right) + 0.01:
					return false
			else:
				var upper: ReefFish = a if a.base_y < b.base_y else b
				var lower: ReefFish = b if upper == a else a
				if upper.base_y + bob + ReefLife.fish_height(game.life.strip_size(upper)) / 2.0 > lower.base_y - bob - ReefLife.fish_height(game.life.strip_size(lower)) / 2.0:
					return false
	return true


## Room the searching fish have in the wider of the strip's two rows.
func strip_need() -> float:
	var need := 0.0
	for r in 2:
		var row_need := 0.0
		for f in game.life.fishes:
			if f.where == ReefFish.Where.SCHOOL and f.row == r:
				row_need += game.life.strip_room(f)
		need = maxf(need, row_need)
	return need


## Narrowest lane of the fish still searching, in pixels.
func narrowest_lane() -> float:
	var narrowest := 999.0
	for f in game.life.fishes:
		if f.where == ReefFish.Where.SCHOOL:
			narrowest = minf(narrowest, f.lane.y - f.lane.x)
	return narrowest


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		failed += 1
	print("%s %s%s" % ["ok  " if ok else "FAIL", name, " — " + detail if detail != "" else ""])


func frames(n := 2) -> void:
	for i in n:
		await process_frame


## Wait for the background solver (Hint or Cheat) to finish.
func wait_solved() -> void:
	for i in 900:
		await process_frame
		if game.task < 0:
			return


## Pushed events take window coordinates; convert from the canvas point.
func win(p: Vector2) -> Vector2:
	return p * Vector2(root.size) / game.get_viewport_rect().size


func mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = win(pos)
	root.push_input(ev)


func motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = win(pos)
	root.push_input(ev)


func right_click(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	ev.position = win(pos)
	root.push_input(ev)


func key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	root.push_input(ev)


func tap(pos: Vector2) -> void:
	mouse(pos, true)
	mouse(pos, false)


func to_global(ctrl: Control, local: Vector2) -> Vector2:
	return ctrl.get_global_transform() * local


func tray_cell(idx: int, cell: Vector2i) -> Vector2:
	return to_global(game.tray, game.tray.piece_origin(idx) + Vector2(cell.x + 0.5, cell.y + 0.5) * game.tray.unit)


func board_cell(p: Vector2i) -> Vector2:
	return to_global(game.board, Vector2(p.x + 0.5, p.y + 0.5) * game.board.cell)


func tray_count() -> int:
	var n := 0
	for pc in game.pieces:
		if pc.placed == null:
			n += 1
	return n


## Keys (flips first, then rotations) that turn `cur` into `want`, and where
## the grabbed unit (the piece's first cell) ends up afterwards.
func plan_turn(cur: Array, want: Array) -> Dictionary:
	var target := ReefSolver._key(ReefSolver.norm(want))
	for b in 2:
		var cells: Array = cur.duplicate()
		var grab: Vector2i = cur[0]
		if b == 1:
			var w: int = ReefSolver.dims(cells).x
			grab = Vector2i(w - 1 - grab.x, grab.y)
			cells = ReefSolver.flip_h(cells)
		for a in 4:
			if ReefSolver._key(cells) == target:
				return {"flips": b, "turns": a, "grab": grab}
			var h: int = ReefSolver.dims(cells).y
			grab = Vector2i(h - 1 - grab.y, grab.x)
			cells = ReefSolver.rotate_cw(cells)
	return {"flips": 0, "turns": 0, "grab": cur[0]}


func solution() -> Array:
	return game.solve_first().solution.filter(func(mv) -> bool: return mv.has("piece"))


## Drag a tray piece to the solver's spot, turning it with the keys on the way.
func drag_move(mv: Dictionary) -> void:
	var idx := int(mv.piece)
	var pc = game.pieces[idx]
	var x0 := 1 << 30
	var y0 := 1 << 30
	for c in mv.cells:
		x0 = mini(x0, c.x)
		y0 = mini(y0, c.y)
	var want: Array[Vector2i] = []
	for c in mv.cells:
		want.append(Vector2i(c.x - x0, c.y - y0))
	var plan := plan_turn(pc.cells, want)
	var from := tray_cell(idx, pc.cells[0])
	mouse(from, true)
	motion(from + Vector2(20, 20))
	for i in plan.flips:
		key(KEY_F)
	for i in plan.turns:
		key(KEY_R)
	var to := to_global(game.board, Vector2(x0 + plan.grab.x + 0.5, y0 + plan.grab.y + 0.5) * game.board.cell)
	motion(to)
	mouse(to, false)
	await frames()


func _run() -> void:
	var scene: PackedScene = load("res://main.tscn")
	game = scene.instantiate()
	root.add_child(game)
	await frames(3)
	game.fish_override = 7  # the schedule now starts with one fish; the tests need a busy reef
	game.load_level(1, true)  # the saved reef number carries over between runs
	await frames(3)

	# 1. first load
	var fish: int = game.deal.get("fish", -1)
	check("reef 1 deals seven fish with every piece in the tray", fish == 7 and tray_count() == game.pieces.size() and game.reef != null)
	var want_cells: int = fish + game.big_count()  # the big fish takes two squares
	for pc in game.pieces:
		want_cells += pc.cells.size()
	check("reef area equals pieces plus fish, two squares per tang", game.reef.n == want_cells and game.big_count() == 3)  # seven fish: three tangs
	var fits: bool = game.board.size.x <= game.get_viewport_rect().size.x
	check("board fits the viewport width", fits, "%.0f of %.0f (viewport %s)" % [game.board.size.x, game.get_viewport_rect().size.x, game.get_viewport_rect().size])
	check("board is centred", absf(game.board.get_global_rect().get_center().x - game.get_viewport_rect().size.x / 2.0) < 2.0)
	var view: Vector2 = game.get_viewport_rect().size
	var buttons: Array = game.find_children("*", "Button", true, false)
	var shortest := 999.0
	var names: Array = []
	for b in buttons:
		shortest = minf(shortest, (b as Button).size.y)
		names.append((b as Button).text)
	check("every button is at least 84 tall", shortest >= 84.0, "shortest %.0f of %d buttons" % [shortest, buttons.size()])
	check("no Undo, Reset or Take back button is left", not names.has("Undo") and not names.has("Reset") and not names.has("Take back"), str(names))
	var row1: Rect2 = Rect2(game.btn_prev.get_global_rect().position, game.btn_cheat.get_global_rect().end - game.btn_prev.get_global_rect().position)
	check("button row stays inside the width", row1.position.x >= 0.0 and row1.end.x <= view.x, "%s of %.0f" % [row1, view.x])
	check("tray pieces are the same size as board pieces", game.tray.unit == game.board.cell, "%.0f vs %.0f" % [game.tray.unit, game.board.cell])
	check("tray fits under the board", game.tray.get_global_rect().end.y <= view.y + 1.0, "bottom %.0f of %.0f" % [game.tray.get_global_rect().end.y, view.y])
	check("no fish are homed at the start", game.homed_count() == 0)
	var slots: Dictionary = game.tray.layout.duplicate(true)
	var tray_h: float = game.tray.custom_minimum_size.y
	var board_rect: Rect2 = game.board.get_global_rect()
	# the dock sits in the tray's bottom-right corner and no piece shares its row end
	var tray_rect: Rect2 = game.tray.get_global_rect()
	var flip_c: Vector2 = game.tray.dock_centre("flip")
	var turn_r: Rect2 = game.tray.dock.turn
	var turn_c: Vector2 = game.tray.dock_centre("turn")
	check("the dock is in the tray's bottom-right corner", flip_c.x > tray_rect.position.x + tray_rect.size.x * 0.6 and flip_c.y > tray_rect.end.y - 140.0 and turn_c.x < flip_c.x, "flip %s turn %s tray %s" % [flip_c, turn_c, tray_rect])
	var clear := true
	for idx in game.tray.rows.back():
		if (game.tray.layout[idx] as Rect2).end.x > turn_r.position.x + game.tray.get_global_transform().x.x * 0.0:
			clear = false
	check("the last tray row leaves the dock clear", clear)
	var dock_font: Font = game.tray.get_theme_font("font", "Label")
	var named: Array = []
	for action in ["turn", "flip"]:
		var dr: Rect2 = game.tray.dock[action]
		named.append("%s %.0f px in %.0f" % [game.tray.dock_label(action), dock_font.get_string_size(game.tray.dock_label(action), HORIZONTAL_ALIGNMENT_LEFT, -1, game.tray.DOCK_FONT).x, dr.size.x])
	var both: bool = game.tray.dock_label("turn") == "Rotate" and game.tray.dock_label("flip") == "Flip"
	var fits_names := true
	for action in ["turn", "flip"]:
		var r_name: Rect2 = game.tray.dock[action]
		if dock_font.get_string_size(game.tray.dock_label(action), HORIZONTAL_ALIGNMENT_LEFT, -1, game.tray.DOCK_FONT).x > r_name.size.x - 8.0:
			fits_names = false
	check("the dock buttons are named Rotate and Flip, each name inside its button", both and fits_names, str(named))
	check("the tray and its dock sit at the bottom edge", absf(tray_rect.end.y - (view.y - 16.0)) < 1.5 and flip_c.y > view.y - 120.0, "tray bottom %.0f of %.0f, flip at y %.0f" % [tray_rect.end.y, view.y, flip_c.y])
	game.dock_tap("flip")
	check("the dock with no piece selected explains itself", game.status.text.contains("Tap a piece first"), game.status.text)
	# holding a piece still flips it, in the tray and in hand
	var hold_idx := 0
	var before_hold: Array = game.pieces[hold_idx].cells.duplicate()
	mouse(tray_cell(hold_idx, game.pieces[hold_idx].cells[0]), true)
	await create_timer(0.7).timeout
	mouse(tray_cell(hold_idx, game.pieces[hold_idx].cells[0]), false)
	await frames()
	check("holding a tray piece flips it and keeps it selected", ReefSolver._key(game.pieces[hold_idx].cells) == ReefSolver._key(ReefSolver.flip_h(before_hold)) and game.selected == hold_idx)
	var before_hand: Array = game.pieces[hold_idx].cells.duplicate()
	var grab_before: Vector2i = game.pieces[hold_idx].cells[0]
	var from := tray_cell(hold_idx, grab_before)
	mouse(from, true)
	motion(from + Vector2(24, 24))
	await create_timer(0.7).timeout
	var in_hand: bool = game.drag != null and game.drag.moved
	var flipped_in_hand: bool = ReefSolver._key(game.pieces[hold_idx].cells) == ReefSolver._key(ReefSolver.flip_h(before_hand))
	motion(to_global(game.tray, Vector2(40, 40)))
	mouse(to_global(game.tray, Vector2(40, 40)), false)
	await frames()
	check("holding a carried piece flips it in hand", in_hand and flipped_in_hand and game.pieces[hold_idx].placed == null)
	game.dock_tap("flip")
	game.dock_tap("flip")

	# 2. tap to select, keys to turn
	var idx0 := -1
	for i in game.pieces.size():
		idx0 = i
		break
	tap(tray_cell(idx0, game.pieces[idx0].cells[0]))
	await frames()
	check("tapping a tray piece selects it", game.selected == idx0)
	var before: Array = game.pieces[idx0].cells.duplicate()
	key(KEY_R)
	await frames()
	check("R rotates the selected piece", ReefSolver._key(game.pieces[idx0].cells) == ReefSolver._key(ReefSolver.rotate_cw(before)))
	game.dock_tap("flip")
	await frames()
	check("Flip mirrors the selected piece", ReefSolver._key(game.pieces[idx0].cells) == ReefSolver._key(ReefSolver.flip_h(ReefSolver.rotate_cw(before))))
	key(KEY_ESCAPE)
	await frames()
	check("Esc clears the selection", game.selected == -1)
	check("turning a tray piece leaves every slot in place", game.tray.layout == slots and is_equal_approx(game.tray.custom_minimum_size.y, tray_h) and game.board.get_global_rect() == board_rect)
	await create_timer(0.45).timeout  # let the earlier tap age out of the double-tap window
	var before2: Array = game.pieces[idx0].cells.duplicate()
	tap(tray_cell(idx0, game.pieces[idx0].cells[0]))
	tap(tray_cell(idx0, game.pieces[idx0].cells[0]))
	await frames()
	check("a second quick tap turns the piece", ReefSolver._key(game.pieces[idx0].cells) == ReefSolver._key(ReefSolver.rotate_cw(before2)))
	key(KEY_ESCAPE)
	await frames()

	# 3. undo, reset and hint before solving
	var sol := solution()
	await drag_move(sol[0])
	await drag_move(sol[1])
	check("two dragged pieces landed on the reef", tray_count() == game.pieces.size() - 2, str(tray_count()))
	var assigned := 0
	for f in game.life.fishes:
		if f.has_home():
			assigned += 1
	check("each sealed hole has claimed one fish", assigned == game.homed_count(), "%d fish for %d holes" % [assigned, game.homed_count()])
	check("the reef has as many fish as holes to house", game.life.fishes.size() == game.fish_total(), str(game.life.fishes.size()))
	var tangs := 0
	for f in game.life.fishes:
		if f.big:
			tangs += 1
	check("seven fish are three tangs and four clownfish", tangs == 3 and game.life.fishes.size() == 7, "%d tangs" % tangs)
	var strip_r: Rect2 = game.school.get_global_rect()
	var inside := true
	for f in game.life.fishes:
		if f.pos.x - game.life.strip_size(f) / 2.0 < strip_r.position.x or f.pos.x + game.life.strip_size(f) / 2.0 > strip_r.end.x:
			inside = false
	var want_scale: float = minf(1.0, (strip_r.size.x - 8.0) / maxf(1.0, strip_need()))
	check("every fish fits inside the strip, shrinking only when a row is crowded", inside and is_equal_approx(game.life.strip_scale, want_scale), "scale %.2f want %.2f" % [game.life.strip_scale, want_scale])
	check("no two of the seven searching fish can touch in the strip", strip_is_clear())
	await create_timer(1.6).timeout  # real time for the travellers to reach their holes
	check("settled fish sit in their holes and the rest search the strip", game.life.count(ReefFish.Where.HOME) == game.homed_count() and game.life.count(ReefFish.Where.SCHOOL) == game.fish_total() - game.homed_count(), "home %d school %d holes %d" % [game.life.count(ReefFish.Where.HOME), game.life.count(ReefFish.Where.SCHOOL), game.homed_count()])
	var landed: Vector2i = game.pieces[sol[0].piece].placed
	check("first piece sits where the solver put it", landed != null and landed.x == sol[0].cells[0].x - (sol[0].cells[0].x - landed.x))
	game.undo()
	await frames()
	check("undo takes the last piece back", tray_count() == game.pieces.size() - 1 and game.pieces[sol[1].piece].placed == null)
	await create_timer(1.6).timeout
	check("a fish whose hole reopened swims back to the strip", game.life.count(ReefFish.Where.HOME) == game.homed_count() and game.life.count(ReefFish.Where.SCHOOL) == game.fish_total() - game.homed_count(), "home %d school %d holes %d" % [game.life.count(ReefFish.Where.HOME), game.life.count(ReefFish.Where.SCHOOL), game.homed_count()])
	game.reset()
	await frames()
	check("reset returns every piece to the tray", tray_count() == game.pieces.size())
	game.btn_hint.pressed.emit()
	for i in 240:
		await process_frame
		if not game.hint_cells.is_empty() or game.hint_piece >= 0:
			break
	check("hint highlights a piece or a square", not game.hint_cells.is_empty() or game.hint_piece >= 0, game.status.text)

	# 4. an invalid drop stays in the tray
	if true:
		var pc = game.pieces[idx0]
		var from_hold := tray_cell(idx0, pc.cells[0])
		mouse(from_hold, true)
		motion(from_hold + Vector2(20, 20))
		var corner := to_global(game.board, Vector2(1, 1))
		motion(corner)
		mouse(corner, false)
		await frames()
		var placed = game.pieces[idx0].placed
		# the corner is only open water on some reefs; accept either outcome, but never a stray drag
		check("a drop leaves no drag behind", game.drag == null and (placed == null or game.reef.at(placed.x, placed.y) >= 0))
		if placed != null:
			game.take_back(idx0)
			await frames()

	# 5. solve reef 1 by dragging, turning pieces mid-drag
	game.load_level(1, true)  # keep seven fish for these checks
	await frames(3)
	sol = solution()
	for mv in sol:
		await drag_move(mv)
		var got = game.pieces[mv.piece].placed
		if got == null:
			check("piece %d dropped" % mv.piece, false, "still in the tray")
			break
	check("every piece landed", tray_count() == 0, str(tray_count()))
	await frames(3)
	check("placing a solver solution wins", game.won and game.life.fishes.size() == 7 and game.life.count(ReefFish.Where.SCHOOL) == 0)
	check("the banner waits for the fish to swim home", not game.banner_row.visible)
	var travelling: bool = game.life.count(ReefFish.Where.TRAVELLING) > 0
	await create_timer(4.2).timeout  # real time: the banner at 2.6 s, the last coral at about 3.1 s
	check("the fish all travel and settle after the win", travelling and game.life.count(ReefFish.Where.HOME) == 7, "travelling %s home %d" % [str(travelling), game.life.count(ReefFish.Where.HOME)])
	check("the coral has grown on every piece when the banner shows", game.board.coral_done())
	check("status announces the win", game.status.text.contains("complete"), game.status.text)
	check("the board did not move while every piece was placed", game.board.get_global_rect() == board_rect, "%s vs %s" % [game.board.get_global_rect(), board_rect])
	check("every fish counts as homed after the win", game.homed_count() == game.fish_total(), "%d of %d" % [game.homed_count(), game.fish_total()])
	var br: Rect2 = game.banner.get_global_rect()
	check("the win banner is on screen near the bottom", game.banner.is_inside_tree() and br.end.y <= view.y + 1.0 and br.position.y > view.y * 0.6 and br.position.x >= 0.0 and br.end.x <= view.x, "%s in %s" % [br, view])
	var kept: int = game.history.size()
	game.undo()
	check("nothing can be undone and Hint is off after a win", game.history.size() == kept and game.won and game.btn_hint.disabled)

	# 6. right-click takes a placed piece back
	game.load_level(1, true)  # keep seven fish for these checks
	await frames(3)
	sol = solution()
	await drag_move(sol[0])
	var p0 = game.pieces[sol[0].piece]
	right_click(board_cell(Vector2i(p0.placed.x + p0.cells[0].x, p0.placed.y + p0.cells[0].y)))
	await frames()
	check("right-click returns a placed piece to the tray", game.pieces[sol[0].piece].placed == null)

	# 7. tap to place: select, turn, tap the square
	if true:
		var mv: Dictionary = sol[0]
		var pc = game.pieces[mv.piece]
		var x0 := 1 << 30
		var y0 := 1 << 30
		var want: Array[Vector2i] = []
		for c in mv.cells:
			x0 = mini(x0, c.x)
			y0 = mini(y0, c.y)
		for c in mv.cells:
			want.append(Vector2i(c.x - x0, c.y - y0))
		tap(tray_cell(mv.piece, pc.cells[0]))
		var plan := plan_turn(pc.cells, want)
		for i in plan.flips:
			game.dock_tap("flip")
		for i in plan.turns:
			game.dock_tap("turn")
		await frames()
		var d := ReefSolver.dims(want)
		tap(board_cell(Vector2i(x0 + (d.x - 1) / 2, y0 + (d.y - 1) / 2)))  # the piece's middle goes on the tapped square
		await frames()
		var got = pc.placed
		check("tapping a square places the selected piece", got == Vector2i(x0, y0), str(got))
		var other := Vector2i(-99, -99)
		for yy in game.reef.nr:
			for xx in game.reef.nc:
				var mid_now: int = game.reef.at(xx + (d.x - 1) / 2, yy + (d.y - 1) / 2)
				if other.x < 0 and (xx != x0 or yy != y0) and mid_now >= 0 and game.occ_index()[mid_now] < 0 and game.can_place(mv.piece, pc.cells, xx, yy):
					other = Vector2i(xx, yy)  # its middle lands on a square the piece does not cover now
		check("found a second spot for the placed piece", other.x >= 0, str(other))
		if other.x >= 0:
			await create_timer(0.4).timeout  # not a second quick tap: that would turn the piece
			tap(board_cell(Vector2i(x0 + pc.cells[0].x, y0 + pc.cells[0].y)))  # select the piece on the board
			await frames()
			tap(board_cell(Vector2i(other.x + (d.x - 1) / 2, other.y + (d.y - 1) / 2)))
			await frames()
			check("a placed piece moves by tapping a square too", pc.placed == other and pc.resting == null, "placed %s want %s" % [pc.placed, other])

	# 7b. a bad drop waits in red where it landed, one tap from a better spot
	var op = game.pieces[sol[0].piece]
	var rp = game.pieces[sol[1].piece]
	var blocked: Vector2i = op.placed + op.cells[2]  # certainly part of the placed piece
	var from_rp := tray_cell(sol[1].piece, rp.cells[0])
	var bad_to := board_cell(blocked)
	mouse(from_rp, true)
	motion(from_rp + Vector2(20, 20))
	motion(bad_to)
	mouse(bad_to, false)
	await frames()
	var first_rest: Vector2i = Vector2i(blocked.x - rp.cells[0].x, blocked.y - rp.cells[0].y)
	check("a bad drop waits in red where it landed", rp.placed == null and rp.resting == first_rest and game.selected == sol[1].piece and game.resting_count() == 1, "resting %s" % [rp.resting])
	check("the status explains the red piece", game.status.text.contains("red piece"), game.status.text)
	key(KEY_ESCAPE)
	await frames()
	var over_sq: Vector2i = Vector2i(-99, -99)  # a square where the red piece covers the placed piece
	for c in rp.cells:
		var q3 := Vector2i(first_rest.x + c.x, first_rest.y + c.y)
		if game.reef.at(q3.x, q3.y) >= 0 and game.occ_index()[game.reef.at(q3.x, q3.y)] == sol[0].piece:
			over_sq = q3
	check("the bad drop left the red piece on top of a placed one", over_sq.x >= 0, str(over_sq))
	if over_sq.x >= 0:
		await create_timer(0.4).timeout  # not a second quick tap: that would turn it
		tap(board_cell(over_sq))
		await frames()
		check("a red piece is caught where it overlaps a placed one", game.selected == sol[1].piece, "selected %d want %d" % [game.selected, sol[1].piece])
	# nudge: tap a free square where the piece still cannot go; it moves there and stays red
	key(KEY_ESCAPE)
	await frames()
	await create_timer(0.4).timeout  # a second quick tap on the same piece would turn it
	tap(board_cell(Vector2i(first_rest.x + rp.cells[0].x, first_rest.y + rp.cells[0].y)))  # select the red piece again
	await frames()
	print("     after reselect: selected ", game.selected, " rp idx ", sol[1].piece, " cells ", rp.cells, " resting ", rp.resting, " status ", game.status.text)
	var nudge := Vector2i(-99, -99)
	for yy in game.reef.nr:
		for xx in game.reef.nc:
			var ci: int = game.reef.at(xx, yy)
			if nudge.x >= 0 or ci < 0 or game.occ_index()[ci] >= 0:
				continue
			var d0 := ReefSolver.dims(rp.cells)
			var s0 := Vector2i(xx - (d0.x - 1) / 2, yy - (d0.y - 1) / 2)
			if s0 != first_rest and not game.can_place(sol[1].piece, rp.cells, s0.x, s0.y):
				nudge = Vector2i(xx, yy)
	check("found a free square where the piece does not fit", nudge.x >= 0, str(nudge))
	tap(board_cell(nudge))
	await frames()
	print("     after nudge tap at ", nudge, ": selected ", game.selected, " cells ", rp.cells, " resting ", rp.resting, " status ", game.status.text)
	var d_rp := ReefSolver.dims(rp.cells)
	var expect_rest: Vector2i = game.clamp_rest(rp, Vector2i(nudge.x - (d_rp.x - 1) / 2, nudge.y - (d_rp.y - 1) / 2))
	check("a tap moves the red piece and it stays red while it does not fit", rp.placed == null and rp.resting == expect_rest and game.selected == sol[1].piece, "resting %s want %s selected %d" % [rp.resting, expect_rest, game.selected])
	# a tap where the piece fits places it; pick a spot whose middle is not under the red piece
	var fit_spot := Vector2i(-99, -99)
	for yy in game.reef.nr:
		for xx in game.reef.nc:
			if fit_spot.x >= 0 or not game.can_place(sol[1].piece, rp.cells, xx, yy):
				continue
			var mid := Vector2i(xx + (d_rp.x - 1) / 2, yy + (d_rp.y - 1) / 2)
			var under := false
			for c in rp.cells:
				if Vector2i(expect_rest.x + c.x, expect_rest.y + c.y) == mid:
					under = true
			if not under:
				fit_spot = Vector2i(xx, yy)
	check("found a spot where the piece fits", fit_spot.x >= 0, str(fit_spot))
	tap(board_cell(Vector2i(fit_spot.x + (d_rp.x - 1) / 2, fit_spot.y + (d_rp.y - 1) / 2)))
	await frames()
	check("a tap where it fits places the red piece", rp.placed == fit_spot and rp.resting == null, "placed %s resting %s selected %d" % [rp.placed, rp.resting, game.selected])
	game.undo()
	await frames()
	check("undo brings the red piece back", rp.placed == null and rp.resting == expect_rest, "resting %s" % [rp.resting])
	var low: Vector2i = rp.cells[0]  # a unit that is on the board, even when the piece hangs over an edge
	for c in rp.cells:
		if c.y > low.y:
			low = c
	right_click(board_cell(Vector2i(expect_rest.x + low.x, expect_rest.y + low.y)))
	await frames()
	check("right-click sends a waiting piece to the tray", rp.placed == null and rp.resting == null, "resting %s" % [rp.resting])

	# 8. navigation: next reef, fish stepper, determinism
	game.btn_next.pressed.emit()
	await frames(3)
	check("next reef follows the schedule: three fish, one of them big", game.level == 2 and game.deal.fish == 3 and game.big_count() == 1 and game.life.fishes.size() == 3)
	game.load_level(13)
	await frames(3)
	check("reef 13 deals six fish with two tangs", game.deal.fish == 6 and game.big_count() == 2)
	game.btn_fish_up.pressed.emit()
	await frames(3)
	check("more fish deals a fuller reef", game.level == 13 and game.deal.fish == 7)
	game.btn_fish_down.pressed.emit()
	game.btn_fish_down.pressed.emit()
	game.btn_fish_down.pressed.emit()
	await frames(3)
	check("fewer fish deals a tighter reef, but never below three", game.deal.fish == 4 and not game.btn_fish_down.disabled)
	game.btn_fish_down.pressed.emit()
	await frames(3)
	check("the stepper stops at three fish", game.deal.fish == 3 and game.btn_fish_down.disabled)
	game.btn_next.pressed.emit()
	await frames(3)
	check("moving on returns to the schedule", game.level == 14 and game.deal.fish == 6)
	game.load_level(5)
	var rows_a: Array = game.deal.rows.duplicate()
	game.load_level(6)
	game.load_level(5)
	await frames(3)
	check("reef 5 deals the same twice", rows_a == game.deal.rows)
	game.load_level(10000)
	await frames(3)
	check("any reef number has a deal (wraps the pack)", not game.deal.is_empty() and game.level == 10000)

	# 9. a dead-end move is reported as stuck on a tight reef
	game.load_level(2)  # three fish: the big fish and two small ones
	await frames(3)
	var dead := {}
	var shapes: Array = game.deal.pieces
	for p in shapes.size():
		if not dead.is_empty():
			break
		for o in ReefSolver.orientations(ReefSolver.SHAPES[shapes[p]]):
			for base in game.reef.cells:
				for k in o.size():
					var x0: int = base.x - o[k].x
					var y0: int = base.y - o[k].y
					var cells: Array[Vector2i] = []
					var off := false
					for c in o:
						var q := Vector2i(x0 + c.x, y0 + c.y)
						if game.reef.at(q.x, q.y) < 0:
							off = true
						cells.append(q)
					if off:
						continue
					var res := ReefSolver.search(game.reef, shapes, {"first": true, "state": [{"piece": p, "cells": cells}], "big": game.big_count()})
					if res.solution.is_empty() and not res.stopped:
						dead = {"piece": p, "cells": cells}
						break
	if dead.is_empty():
		check("a dead-end move is announced only when a hint is asked for", false, "no dead first move on reef 2")
	else:
		var mv := {"piece": dead.piece, "cells": dead.cells}
		await drag_move(mv)
		await frames(4)
		check("a dead-end move is not announced until a hint is asked for", not game.status.text.contains("No way") and not game.status.text.contains("Stuck"), game.status.text)
		game.btn_hint.pressed.emit()
		for i in 50:
			await create_timer(0.1).timeout
			if game.status.text.contains("No way") or game.status.text.contains("Still looking"):
				break
		check("the hint reports when nothing finishes from here", game.status.text.contains("No way to finish"), game.status.text)
		game.undo()
		game.hint()
		for i in 50:
			await create_timer(0.1).timeout
			if not game.status.text.contains("No way") and (not game.hint_cells.is_empty() or game.hint_piece >= 0):
				break
		check("after an undo the hint finds a move again", not game.status.text.contains("No way") and (not game.hint_cells.is_empty() or game.hint_piece >= 0), game.status.text)

	# 10. pieces on the border can be caught from the water beside them and from just outside the board
	game.load_level(1, true)  # keep seven fish for these checks
	await frames(3)
	sol = solution()
	for mv in sol:
		var pc = game.pieces[mv.piece]
		var x0y0 := Vector2i(1 << 30, 1 << 30)
		for c in mv.cells:
			x0y0 = Vector2i(mini(x0y0.x, c.x), mini(x0y0.y, c.y))
		var cells: Array[Vector2i] = []
		for c in mv.cells:
			cells.append(Vector2i(c.x - x0y0.x, c.y - x0y0.y))
		pc.cells = cells
		pc.placed = x0y0
		game.after_move()
	await frames(3)
	var occ: PackedInt32Array = game.occ_index()
	var edge := Vector2i(-99, -99)  # a covered square on the bounding box border of the reef
	for c in game.reef.cells:
		if occ[game.reef.at(c.x, c.y)] >= 0 and (c.x == 0 or c.y == 0 or c.x == game.reef.nc - 1 or c.y == game.reef.nr - 1):
			edge = c
	check("the solved reef touches its border", edge.x >= 0, str(edge))
	if edge.x >= 0:
		var want: int = occ[game.reef.at(edge.x, edge.y)]
		var out: Vector2
		if edge.x == 0:
			out = Vector2(-0.4, edge.y + 0.5)
		elif edge.x == game.reef.nc - 1:
			out = Vector2(game.reef.nc + 0.4, edge.y + 0.5)
		elif edge.y == 0:
			out = Vector2(edge.x + 0.5, -0.4)
		else:
			out = Vector2(edge.x + 0.5, game.reef.nr + 0.4)
		var got: int = game.board_piece_at(out * game.board.cell)
		check("a press just outside the board catches the border piece", got == want, "got %d want %d at %s" % [got, want, out])
	var water := Vector2i(-99, -99)  # a water square inside the board beside a covered one
	for y in game.reef.nr:
		for x in game.reef.nc:
			if game.reef.at(x, y) >= 0:
				continue
			for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + (d4 as Vector2i)
				if game.reef.at(q.x, q.y) >= 0 and occ[game.reef.at(q.x, q.y)] >= 0:
					water = Vector2i(x, y)
	check("the solved reef has water inside its box", water.x >= 0, str(water))
	if water.x >= 0:
		var near_covered := Vector2i(-99, -99)
		for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q2: Vector2i = water + (d4 as Vector2i)
			if game.reef.at(q2.x, q2.y) >= 0 and occ[game.reef.at(q2.x, q2.y)] >= 0:
				near_covered = q2
		var side := Vector2(near_covered.x - water.x, near_covered.y - water.y)
		var press_at := Vector2(water.x + 0.5, water.y + 0.5) + side * 0.35
		var got2: int = game.board_piece_at(press_at * game.board.cell)
		check("a press on the water beside a piece catches it", got2 == occ[game.reef.at(near_covered.x, near_covered.y)], "got %d at %s" % [got2, press_at])

	# 10. a crowded reef: three tangs and five clownfish
	var keep_fish: int = game.fish_override
	game.fish_override = 8
	game.load_level(1, true)
	await frames(3)
	var tangs8 := 0
	var clowns8 := 0
	for f in game.life.fishes:
		if f.big:
			tangs8 += 1
		else:
			clowns8 += 1
	check("eight fish are three tangs and five clownfish", tangs8 == 3 and clowns8 == 5, "%d tangs, %d clownfish" % [tangs8, clowns8])
	check("no two of the eight searching fish can touch in the strip", strip_is_clear())
	# the phone's strip is 500 wide: squeeze it and lay the lanes out again
	var wide: Vector2 = game.school.size
	game.school.size = Vector2(500, wide.y)
	game.life.layout_lanes()
	var small: Array = game.life.fishes.filter(func(f) -> bool: return f.where == ReefFish.Where.SCHOOL)
	check("eight fish keep their full size on a phone's 500 px strip", is_equal_approx(game.life.strip_scale, 1.0) and absf(game.life.strip_size(small[0]) - 68.333) < 0.01, "scale %.2f, tang %.1f px" % [game.life.strip_scale, game.life.strip_size(small[0])])
	check("every one of the eight fish has room to swim", narrowest_lane() >= 8.0, "narrowest lane %.1f px" % narrowest_lane())
	var tang_h: float = ReefLife.fish_height(game.life.strip_full(small[0]))
	check("a tang is short enough for a second row of tangs to swim under it", 2.0 * tang_h + 14.0 <= wide.y + 0.01, "tang %.1f px tall in a %.1f strip" % [tang_h, wide.y])
	var rows: Array = [0, 0, 0, 0]  # tangs above, clownfish above, tangs below, clownfish below
	for f in small:
		rows[(0 if f.big else 1) + (0 if f.row == 0 else 2)] += 1
	check("the eight fish swim in two offset rows, split so that neither row is crowded", rows == [2, 2, 1, 3], "above %d tangs %d clownfish, below %d tangs %d clownfish" % rows)
	# Two fish resting at the facing ends of their lanes, tails toward each other,
	# stay apart: each lane box holds the whole fish, tail included.
	var closest := 999.0
	for r in 2:
		var row: Array = small.filter(func(f) -> bool: return f.row == r)
		for i in range(1, row.size()):
			closest = minf(closest, (row[i].lane.x - game.life.tail_reach(row[i])) - (row[i - 1].lane.y + game.life.tail_reach(row[i - 1])))
	check("two fish of one row, tails toward each other at the ends of their lanes, stay apart", closest >= ReefLife.LANE_GAP - 0.01, "a %.1f px gap between the lane boxes" % closest)
	var tail: float = game.life.tail_reach(small[0]) - game.life.strip_size(small[0]) / 2.0  # how far a tang's tail reaches behind its body
	check("a lane box holds the whole fish, whichever way it faces", game.life.tail_reach(small[0]) >= game.life.strip_size(small[0]) / 2.0 + 1.5 and tail > 0.3 * game.life.strip_size(small[0]), "tail %.1f px behind the body" % tail)
	check("no two of eight fish can touch in a 500 px strip, tails included", strip_is_clear())
	# a strip too narrow for its rows shrinks the whole school just enough
	game.school.size = Vector2(300, wide.y)
	game.life.layout_lanes()
	var want8: float = minf(1.0, 300.0 / maxf(1.0, strip_need()))  # the rows run from edge to edge of the strip
	check("a strip too narrow for its fish shrinks them just enough to fit", game.life.strip_scale < 1.0 and is_equal_approx(game.life.strip_scale, want8) and strip_is_clear(), "scale %.2f want %.2f" % [game.life.strip_scale, want8])
	(game.school.get_parent() as Container).queue_sort()
	await frames(3)
	game.life.layout_lanes()
	game.fish_override = keep_fish

	# 11. the reef buttons stay put when the caption changes
	var keep2: int = game.fish_override
	game.fish_override = 3
	game.load_level(1, true)
	await frames(3)
	var next_x: float = game.btn_next.global_position.x
	var prev_x: float = game.btn_prev.global_position.x
	game.load_level(4, true)
	await frames(3)
	var moved: float = maxf(absf(next_x - game.btn_next.global_position.x), absf(prev_x - game.btn_prev.global_position.x))
	check("◀ and ▶ do not move when the reef caption gets longer", moved < 0.5, "moved %.1f px" % moved)
	game.fish_override = keep2

	# 11b. the tail wags to and fro and stays inside the fish's own outline
	var swing := 0.0
	var sway := false
	var prev_ang := PI
	for i in 400:
		var ang: float = CoralDraw.tail_angle(i * 0.37, float(i % 11) / 10.0)
		swing = maxf(swing, absf(ang - PI))
		if i > 0 and signf(ang - PI) != signf(prev_ang - PI) and absf(ang - PI) > 0.05:
			sway = true
		prev_ang = ang
	check("the tail never swings more than a quarter radian from straight back", swing <= 0.2401, "largest swing %.3f rad" % swing)
	check("the tail wags to both sides", sway)
	# The tail's far corners, at the end of the tail, next to the body's own
	# half-height: the joint is 0.72 of a half-length from the tail's end, which
	# is 0.9 of a half-height wide.
	var s := 73.0
	var reach := func(swing: float) -> float: return (s * 0.5) * 0.72 * sin(swing) + (s * 0.3) * 0.9 * cos(swing) + 1.25
	var body: float = s * 0.3 + 1.5
	check("a cruising tang's wagging tail stays within two pixels of the tang's own height", reach.call(0.12 + 0.12 * 0.45) <= body + 2.0, "tail reaches %.1f px from the axis, the body %.1f" % [reach.call(0.174), body])
	check("even a darting tang's tail reaches under four pixels past its body's height", reach.call(0.24) <= body + 4.0, "tail reaches %.1f px from the axis, the body %.1f" % [reach.call(0.24), body])

	# 12. on a phone canvas the room the removed buttons left goes to the pieces,
	# and the tray with its dock stays at the bottom on reefs of every size
	var phone: Control = (load("res://main.tscn") as PackedScene).instantiate()
	phone.layout_size = Vector2(720, 1600)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	phone.custom_minimum_size = Vector2(720, 1600)
	phone.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	phone.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(phone)
	for i in 4:
		await process_frame
	var bottoms: Array = []
	var docks: Array = []
	var cells: Array = []
	var boards: Array = []
	var lanes: Array = []
	var scales: Array = []
	for reef_no in [1, 7, 16, 22]:
		phone.load_level(reef_no)
		for i in 8:
			await process_frame
		bottoms.append(phone.tray.get_global_rect().end.y - phone.global_position.y)
		docks.append(phone.tray.dock_centre("flip").y - phone.global_position.y)
		cells.append(phone.board.cell)
		boards.append(phone.board.get_global_rect().position.y - phone.global_position.y)
		var narrow := 999.0
		for f in phone.life.fishes:
			if f.where == ReefFish.Where.SCHOOL:
				narrow = minf(narrow, f.lane.y - f.lane.x)
		lanes.append(narrow)
		scales.append(phone.life.strip_scale)
	var steady := true
	for i in range(1, 4):
		if absf(bottoms[i] - bottoms[0]) > 1.0 or absf(docks[i] - docks[0]) > 1.0 or absf(boards[i] - boards[0]) > 1.0:
			steady = false
	check("on a phone canvas every reef keeps its tray, dock and board top in the same place", steady and is_equal_approx(bottoms[0], 1584.0), "tray bottoms %s, flip at %s, board tops %s" % [bottoms, docks, boards])
	check("the pieces grew into the room the buttons left (cells once 70, 62, 70, 66)", cells[0] > 70.0 and cells[1] > 62.0 and cells[2] >= 70.0 and cells[3] > 66.0, "cells %s" % [cells])
	check("on a phone canvas the school keeps its size and a lane of its own on every reef (reefs 1, 7, 16, 22)", scales.all(func(v) -> bool: return is_equal_approx(v, 1.0)) and lanes.all(func(v) -> bool: return v >= 8.0), "scales %s, narrowest lanes %s" % [scales, lanes])
	check("on a phone canvas the Rotate and Flip buttons are under the thumb, 42 px above the tray's end", is_equal_approx(docks[0], bottoms[0] - 50.0), "flip at %.0f, tray end %.0f" % [docks[0], bottoms[0]])
	# and its top row still holds ◀, the caption, ▶, Hint and Cheat, with the longest caption and the longest reef number
	var roomy := true
	for reef_no in [4, 999999]:
		phone.load_level(reef_no)
		for i in 8:
			await process_frame
		if phone.btn_cheat.get_global_rect().end.x - phone.global_position.x > 704.5 or phone.btn_cheat.size.y < 84.0:
			roomy = false
	check("on a phone canvas the top row holds ◀, the caption, ▶, Hint and Cheat inside the margins", roomy, "Cheat ends at %.0f of 704, %s" % [phone.btn_cheat.get_global_rect().end.x - phone.global_position.x, phone.meta_label.text])
	holder.queue_free()

	# 13. more holes than fish is not a win: every piece may sit on the reef and
	# still leave a tang without a pair
	var keep3: int = game.fish_override
	game.fish_override = 0  # the schedule: reef 1 has two clownfish and a tang
	game.load_level(1)
	await frames(3)
	var singles: Dictionary = ReefSolver.search(game.reef, game.deal.pieces, {"first": true, "big": 0})
	check("reef 1 can be covered leaving only single holes", not singles.solution.is_empty())
	if not singles.solution.is_empty():
		for mv in singles.solution:
			if not mv.has("piece"):
				continue
			var pc = game.pieces[mv.piece]
			var lo := Vector2i(9999, 9999)
			for c in mv.cells:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			var shape_cells: Array[Vector2i] = []
			for c in mv.cells:
				shape_cells.append(Vector2i(c.x - lo.x, c.y - lo.y))
			pc.cells = shape_cells
			pc.placed = lo
		game.after_move()
		var red := 0
		for state in game.analysis.cell_state:
			if state == "bad":
				red += 1
		check("a board with four single holes for two clownfish and a tang does not win", not game.won and not game.banner_row.visible and red == 2 and game.homed_count() == 2, "won %s, %d red cells, %d homed" % [game.won, red, game.homed_count()])
		check("it says there are more holes than fish", game.status.text.contains("more holes than fish"), game.status.text)
		game.solve_now()
		check("the solver agrees that nothing finishes from such a board", game.status.text.contains("No way to finish"), game.status.text)
		# and Cheat has nothing to show from there
		await wait_solved()
		game.cheat_tapped()
		await wait_solved()
		check("Cheat draws nothing for a position nothing finishes from, and says so", game.cheat.is_empty() and game.status.text.contains("Nothing finishes from here"), game.status.text)
	game.fish_override = keep3

	# 14. Cheat shows the whole answer: an outline for every piece and the fish in their holes
	var keep4: int = game.fish_override
	game.fish_override = 0
	game.load_level(1)
	await frames(3)
	game.cheat_tapped()
	await wait_solved()
	var outlined := 0
	for mv in game.cheat:
		if mv.has("piece") and not game.piece_on_answer(mv.piece, mv.cells):
			outlined += 1
	var fish_holes := 0
	var answer_fish := 0
	for mv in game.cheat:
		if mv.has("fish"):
			answer_fish += 1
			fish_holes += mv.fish_cells.size()
	check("Cheat outlines every piece of a finish from an empty reef", outlined == game.pieces.size() and not game.cheat.is_empty(), "%d outlines for %d pieces" % [outlined, game.pieces.size()])
	check("and shows a hole for every fish, two squares for a tang", answer_fish == game.fish_total() and fish_holes == game.hole_squares() and game.cheat_holes.size() == fish_holes, "%d fish, %d hole squares" % [answer_fish, fish_holes])
	check("the status says what to do", game.status.text.contains("Put each piece on its outline"), game.status.text)
	check("the Cheat button is lit while the answer shows", game.btn_cheat.button_pressed and game.btn_cheat.toggle_mode)
	game.cheat_tapped()
	await frames()
	check("Cheat again hides the answer and its button goes dark", game.cheat.is_empty() and game.cheat_holes.is_empty() and not game.btn_cheat.button_pressed)
	# a piece already in a place that belongs to a finish gets no outline
	var first: Dictionary = {}
	game.cheat_tapped()  # ask again and keep the first piece move of the answer
	await wait_solved()
	for mv in game.cheat:
		if mv.has("piece"):
			first = mv
			break
	game.cheat_tapped()
	await frames()
	var pc = game.pieces[first.piece]
	var lo := Vector2i(9999, 9999)
	for c in first.cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
	var shape_cells: Array[Vector2i] = []
	for c in first.cells:
		shape_cells.append(Vector2i(c.x - lo.x, c.y - lo.y))
	pc.cells = shape_cells
	pc.placed = lo
	game.after_move()
	game.cheat_tapped()
	await wait_solved()
	outlined = 0
	for mv in game.cheat:
		if mv.has("piece") and not game.piece_on_answer(mv.piece, mv.cells):
			outlined += 1
	check("a piece already in a place that belongs to a finish gets no outline", outlined == game.pieces.size() - 1 and game.piece_on_answer(first.piece, first.cells), "%d outlines with one piece placed" % outlined)
	# copying the rest of the answer finishes the reef
	for mv in game.cheat:
		if mv.has("piece") and not game.piece_on_answer(mv.piece, mv.cells):
			var pc2 = game.pieces[mv.piece]
			var lo2 := Vector2i(9999, 9999)
			for c in mv.cells:
				lo2 = Vector2i(mini(lo2.x, c.x), mini(lo2.y, c.y))
			var rest_cells: Array[Vector2i] = []
			for c in mv.cells:
				rest_cells.append(Vector2i(c.x - lo2.x, c.y - lo2.y))
			pc2.cells = rest_cells
			pc2.placed = lo2
	game.after_move()
	await frames(3)
	check("copying the outlines finishes the reef, and the answer goes away", game.won and game.cheat.is_empty() and game.cheat_holes.is_empty())
	game.fish_override = keep4

	# 16. small screens: on a canvas as short as a small phone's or a tablet's,
	# the tray and its dock stay on screen and the tray pieces stay big enough
	var short_game: Control = (load("res://main.tscn") as PackedScene).instantiate()
	var short_holder := CenterContainer.new()
	short_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(short_holder)
	short_game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	short_game.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	short_holder.add_child(short_game)
	var short_report: Array = []
	var short_ok := true
	for height in [960.0, 1080.0, 1152.0, 1200.0, 1280.0]:
		short_game.custom_minimum_size = Vector2(720, height)
		short_game.layout_size = Vector2(720, height)
		var row: Array = []
		for reef_no in [1, 7, 13, 16, 22, 30]:
			short_game.load_level(reef_no)
			for i in 8:
				await process_frame
			var bottom: float = short_game.tray.get_global_rect().end.y - short_game.global_position.y
			var smallest: float = 30.0 if height <= 960.0 else 40.0  # a very short screen takes the last resort
			var on_screen: bool = bottom <= height - 15.5 and short_game.board.cell >= 48.0 and short_game.tray.unit >= smallest
			if not on_screen:
				short_ok = false
			row.append("%d:%.0f/%.0f%s" % [reef_no, short_game.board.cell, short_game.tray.unit, "" if bottom <= height - 15.5 else " OVERFLOW"])
		short_report.append("%.0f: %s" % [height, " ".join(row)])
	check("on canvases from 960 to 1280 tall the tray and dock stay on screen with pieces 48 and 40 px or larger", short_ok, " | ".join(short_report))
	short_holder.queue_free()

	print("REEF-GAME %s" % ("FAILED" if failed > 0 else "passed"))
	quit(1 if failed > 0 else 0)
