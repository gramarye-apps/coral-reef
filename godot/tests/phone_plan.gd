extends SceneTree
## Replays a solver solution through the game's own tap logic on a phone-sized
## canvas and prints every tap in phone canvas coordinates, for driving a real
## device. Run headless:
##   godot --headless --path . --script res://tests/phone_plan.gd -- <level> <canvas_height>

var game: Control


func _init() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(3))
	_run()


func v(p: Vector2) -> String:
	return "%.1f %.1f" % [p.x, p.y]


## Phone canvas point for a global (viewport) point.
func cpt(p: Vector2) -> Vector2:
	return p - game.global_position


func centre(ctrl: Control) -> Vector2:
	return cpt(ctrl.get_global_transform() * (ctrl.size / 2.0))


func board_point(p: Vector2) -> Vector2:
	return cpt(game.board.get_global_transform() * p)


## Flips first, then quarter turns, that turn `cur` into `want`.
func plan(cur: Array, want: Array) -> Array:
	var target := ReefSolver._key(ReefSolver.norm(want))
	for b in 2:
		var cells: Array = cur.duplicate()
		if b == 1:
			cells = ReefSolver.flip_h(cells)
		for a in 4:
			if ReefSolver._key(cells) == target:
				return [b, a]
			cells = ReefSolver.rotate_cw(cells)
	return []


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := int(args[0]) if args.size() > 0 else 1
	var canvas_h := float(args[1]) if args.size() > 1 else 1600.0
	game = (load("res://main.tscn") as PackedScene).instantiate()
	game.layout_size = Vector2(720, canvas_h)  # fit the board for the phone's canvas
	# A Control under the window is stretched to the viewport, so a container
	# holds the game at exactly the phone's canvas size.
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	game.custom_minimum_size = Vector2(720, canvas_h)
	game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	game.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(game)
	for i in 4:
		await process_frame
	game.load_level(level)
	for i in 8:
		await process_frame  # let the status text and the tray settle: the dock moves until they do
	print("CANVAS %s BOARD_AT %s BOARD_SIZE %s CELL %.0f TRAY_UNIT %.0f TRAY_BOTTOM %.0f ROTATE %s FLIP %s" % [game.size, v(cpt(game.board.get_global_rect().position)), game.board.size, game.board.cell, game.tray.unit, cpt(game.tray.get_global_rect().end).y, v(cpt(game.tray.dock_centre("turn"))), v(cpt(game.tray.dock_centre("flip")))])
	var strip_r: Rect2 = game.school.get_global_rect()
	print("STRIP %s %s" % [v(cpt(strip_r.position)), v(cpt(strip_r.end))])
	print("SCHOOL size=%s scale=%.3f" % [v(game.school.size), game.life.strip_scale])
	for b in [game.btn_prev, game.btn_next, game.btn_hint, game.btn_fish_down, game.btn_fish_up]:
		var r: Rect2 = b.get_global_rect()
		print("BUTTON %s %s %s" % [b.text, v(cpt(r.position)), v(cpt(r.end))])
	for f in game.life.fishes:
		var drawn: float = minf(game.life.strip_size(f), game.school.size.y - 10.0)
		print("FISH %s where=%d x=%.1f..%.1f (lane %.1f..%.1f) y=%.1f drawn=%.1f" % ["tang" if f.big else "clown", f.where, cpt(Vector2(f.pos.x - drawn / 2.0, 0.0)).x, cpt(Vector2(f.pos.x + drawn / 2.0, 0.0)).x, cpt(Vector2(f.lane.x, 0.0)).x, cpt(Vector2(f.lane.y, 0.0)).x, cpt(Vector2(0.0, f.base_y)).y, drawn])
	# an optional third argument overrides the number of tangs the solution must
	# house (0 lays every piece and leaves single holes only: not a win)
	var tangs: int = game.big_count() if args.size() <= 2 else int(args[2])
	var sol: Array = ReefSolver.search(game.reef, game.deal.pieces, {"first": true, "big": tangs}).solution.filter(func(mv) -> bool: return mv.has("piece"))
	for mv in sol:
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
		var first: Vector2i = pc.cells[0]
		var piece_at: Vector2 = cpt(game.tray.get_global_transform() * (game.tray.piece_origin(idx) + Vector2(first.x + 0.5, first.y + 0.5) * game.tray.unit))
		print("TAP piece %d %s" % [idx, v(piece_at)])
		var steps: Array = plan(pc.cells, want)
		game.selected = idx
		for i in int(steps[0]):
			game.turn(idx, ReefSolver.flip_h)
			print("TAP flip %s" % v(cpt(game.tray.dock_centre("flip"))))
		for i in int(steps[1]):
			game.turn(idx, ReefSolver.rotate_cw)
			print("TAP rotate %s" % v(cpt(game.tray.dock_centre("turn"))))
		# place its middle on the square that puts it at the target; if that square
		# is taken, carry the piece there instead
		var done := false
		var d := ReefSolver.dims(want)
		var tap_cell := Vector2i(x0 + (d.x - 1) / 2, y0 + (d.y - 1) / 2)
		if game.reef.at(tap_cell.x, tap_cell.y) >= 0 and game.board_piece_at(Vector2(tap_cell.x + 0.5, tap_cell.y + 0.5) * game.board.cell) < 0:
			game.selected = idx
			game._tap_cell(game.reef.at(tap_cell.x, tap_cell.y))
			if pc.placed == Vector2i(x0, y0):
				print("TAP cell %s" % v(board_point(Vector2(tap_cell.x + 0.5, tap_cell.y + 0.5) * game.board.cell)))
				done = true
			else:
				game.take_back(idx)
		if not done:
			var from: Vector2 = game.tray.get_global_transform() * (game.tray.piece_origin(idx) + Vector2(pc.cells[0].x + 0.5, pc.cells[0].y + 0.5) * game.tray.unit)
			var to: Vector2 = game.board.get_global_transform() * (Vector2(x0 + pc.cells[0].x + 0.5, y0 + pc.cells[0].y + 0.5) * game.board.cell)
			print("SWIPE %s %s" % [v(cpt(from)), v(cpt(to))])
			game._press(from)
			game._move(from + Vector2(30, 30))
			game._release(to)
			done = pc.placed == Vector2i(x0, y0)
		if not done:
			print("FAIL piece %d" % idx)
			break
			break
		await process_frame
	print("WON %s STATUS %s" % [game.won, game.status.text])
	quit(0)
