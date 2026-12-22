extends SceneTree
## Replays a plan made by phone_plan.gd through real input events, headless.
## Run: godot --headless --path . --script res://tests/plan_replay.gd -- <level> <plan.log>
var game: Control
func _init() -> void:
	create_timer(90.0).timeout.connect(func() -> void: quit(3))
	_run()
func frames(n := 2) -> void:
	for i in n:
		await process_frame
func win(p: Vector2) -> Vector2:
	return (game.global_position + p) * Vector2(root.size) / game.get_viewport_rect().size
func tap(p: Vector2) -> void:
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT
	d.pressed = true
	d.position = win(p)
	root.push_input(d)
	var u := InputEventMouseButton.new()
	u.button_index = MOUSE_BUTTON_LEFT
	u.pressed = false
	u.position = win(p)
	root.push_input(u)
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := int(args[0])
	game = (load("res://main.tscn") as PackedScene).instantiate()
	game.layout_size = Vector2(720, 1600)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	game.custom_minimum_size = Vector2(720, 1600)
	game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	game.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(game)
	await frames(4)
	game.load_level(level)
	await frames(2)
	print("game ", game.get_global_rect(), " tray ", game.tray.get_global_rect(), " unit ", game.tray.unit, " school ", game.school.get_global_rect(), " fish ", game.life.fishes.size())
	var f := FileAccess.open(args[1], FileAccess.READ)
	var n := 0
	while not f.eof_reached():
		var line := f.get_line()
		if not line.begins_with("TAP") and not line.begins_with("SWIPE"):
			continue
		var parts := line.split(" ", false)
		n += 1
		var kind := parts[1]
		if kind == "piece":
			tap(Vector2(float(parts[3]), float(parts[4])))
		elif kind == "cell":
			tap(Vector2(float(parts[2]), float(parts[3])))
		elif kind == "flip" or kind == "rotate":
			tap(Vector2(float(parts[2]), float(parts[3])))
		await frames(2)
		var placed := []
		for i in game.pieces.size():
			if game.pieces[i].placed != null or game.pieces[i].resting != null:
				placed.append("%d@%s%s" % [i, str(game.pieces[i].placed if game.pieces[i].placed != null else game.pieces[i].resting), "" if game.pieces[i].placed != null else "red"])
		print("%d %s %s -> selected %d placed %s status %s" % [n, kind, " ".join(parts.slice(2)), game.selected, str(placed), game.status.text.substr(0, 50)])
	print("WON ", game.won)
	quit(0)
