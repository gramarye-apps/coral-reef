extends SceneTree
## Second device pass, planned on a phone-sized replica: Next reef, Hint, a
## drag with turns, and the fish stepper. Prints taps and swipes in phone
## canvas coordinates. Run headless:
##   godot --headless --path . --script res://tests/phone_plan2.gd -- <level>

var game: Control


func _init() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(3))
	_run()


func v(p: Vector2) -> String:
	return "%.1f %.1f" % [p.x, p.y]


func cpt(p: Vector2) -> Vector2:
	return p - game.global_position


func centre(ctrl: Control) -> Vector2:
	return cpt(ctrl.get_global_transform() * (ctrl.size / 2.0))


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


func corner(mv: Dictionary) -> Vector2i:
	var x0 := 1 << 30
	var y0 := 1 << 30
	for c in mv.cells:
		x0 = mini(x0, c.x)
		y0 = mini(y0, c.y)
	return Vector2i(x0, y0)


func _run() -> void:
	var level := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 1
	game = (load("res://main.tscn") as PackedScene).instantiate()
	game.layout_size = Vector2(720, 1600)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	game.custom_minimum_size = Vector2(720, 1600)
	game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	game.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(game)
	for i in 4:
		await process_frame
	game.load_level(level)
	for i in 8:
		await process_frame  # let the status text and the tray settle: the dock moves until they do
	# win the reef so the banner shows, then plan "Next reef"
	var sol: Array = game.solve_first().solution.filter(func(mv) -> bool: return mv.has("piece"))
	for mv in sol:
		var pc = game.pieces[mv.piece]
		var x0y0 := corner(mv)
		var cells: Array[Vector2i] = []
		for c in mv.cells:
			cells.append(Vector2i(c.x - x0y0.x, c.y - x0y0.y))
		pc.cells = cells
		pc.placed = x0y0
		game.after_move()
	for i in 6:
		await process_frame  # let the banner strip measure itself
	var next_btn: Button = game.banner.find_child("*Button*", true, false)
	print("BANNER %s SIZE %s" % [v(centre(next_btn)), game.size])
	print("TAP next %s" % v(centre(next_btn)))
	game.load_level(level + 1)
	await process_frame
	print("HINT %s" % v(centre(game.btn_hint)))
	game.hint()
	for i in 120:
		await process_frame
		if not game.hint_cells.is_empty() or game.hint_piece >= 0:
			break
	print("hint found: %s" % str(not game.hint_cells.is_empty() or game.hint_piece >= 0))
	game.clear_hint()
	game.refresh()
	# a drag with one piece, turning it first with the buttons
	var sol2: Array = game.solve_first().solution.filter(func(mv) -> bool: return mv.has("piece"))
	var mv: Dictionary = sol2[0]
	var pc = game.pieces[mv.piece]
	var x0y0 := corner(mv)
	var want: Array[Vector2i] = []
	for c in mv.cells:
		want.append(Vector2i(c.x - x0y0.x, c.y - x0y0.y))
	var first_pos: Vector2 = game.tray.get_global_transform() * (game.tray.piece_origin(mv.piece) + Vector2(pc.cells[0].x + 0.5, pc.cells[0].y + 0.5) * game.tray.unit)
	print("TAP piece %s" % v(cpt(first_pos)))
	var steps: Array = plan(pc.cells, want)
	game.selected = mv.piece
	for i in int(steps[0]):
		game.turn(mv.piece, ReefSolver.flip_h)
		print("TAP flip %s" % v(cpt(game.tray.dock_centre("flip"))))
	for i in int(steps[1]):
		game.turn(mv.piece, ReefSolver.rotate_cw)
		print("TAP rotate %s" % v(cpt(game.tray.dock_centre("turn"))))
	var from: Vector2 = game.tray.get_global_transform() * (game.tray.piece_origin(mv.piece) + Vector2(pc.cells[0].x + 0.5, pc.cells[0].y + 0.5) * game.tray.unit)
	var to: Vector2 = game.board.get_global_transform() * (Vector2(x0y0.x + pc.cells[0].x + 0.5, x0y0.y + pc.cells[0].y + 0.5) * game.board.cell)
	print("DRAG %s %s" % [v(cpt(from)), v(cpt(to))])
	game._press(from)
	game._move(from + Vector2(30, 30))
	game._release(to)
	print("drag landed: %s" % str(pc.placed == x0y0))
	print("TAP fish_down %s" % v(centre(game.btn_fish_down)))
	quit(0)
