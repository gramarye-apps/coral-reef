extends SceneTree
## Where the controls of each reef sit on a phone-sized canvas, for driving a
## real device: the text beside the reef number changes from reef to reef, so
## the buttons beside it can move. Run headless:
##   godot --headless --path . --script res://tests/phone_layout.gd -- <canvas_height> <level> [level ...]

var game: Control


func _init() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(3))
	_run()


func v(p: Vector2) -> String:
	return "%.1f %.1f" % [p.x, p.y]


func cpt(p: Vector2) -> Vector2:
	return p - game.global_position


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var canvas_h := float(args[0]) if args.size() > 0 else 1600.0
	game = (load("res://main.tscn") as PackedScene).instantiate()
	game.layout_size = Vector2(720, canvas_h)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	game.custom_minimum_size = Vector2(720, canvas_h)
	game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	game.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(game)
	for i in 4:
		await process_frame
	for i in range(1, args.size()):
		game.load_level(int(args[i]))
		for f in 8:
			await process_frame
		var r: Rect2 = game.btn_next.get_global_rect()
		var l: Rect2 = game.btn_prev.get_global_rect()
		var t: Rect2 = game.level_label.get_parent().get_global_rect()
		var tr: Rect2 = game.tray.get_global_rect()
		var bd: Rect2 = game.board.get_global_rect()
		var kids: Array = []
		for ch in game.get_children():
			if ch is MarginContainer:
				for row in ch.get_child(0).get_children():
					var rr: Rect2 = row.get_global_rect()
					kids.append("%s y %.1f..%.1f miny %.1f" % [row.get_class(), cpt(rr.position).y, cpt(rr.end).y, row.get_combined_minimum_size().y])
		print("ROWS reef %d | %s" % [int(args[i]), " | ".join(kids)])
		print("ROOM reef %d | board %dx%d at y %.0f | cell %.0f | tray unit %.0f, %.0f tall, bottom %.0f | dock %s %s | status %s" % [
			int(args[i]), bd.size.x, bd.size.y, cpt(bd.position).y, game.board.cell, game.tray.unit, tr.size.y, cpt(tr.end).y,
			v(cpt(game.tray.dock_centre("turn"))), v(cpt(game.tray.dock_centre("flip"))), v(cpt(game.status.get_global_rect().position))])
		print("LAYOUT reef %d | '%s' | prev %s..%s | title %s..%s | next %s..%s | hint %s | strip %s" % [
			int(args[i]), game.meta_label.text, v(cpt(l.position)), v(cpt(l.end)), v(cpt(t.position)), v(cpt(t.end)),
			v(cpt(r.position)), v(cpt(r.end)), v(cpt(game.btn_hint.get_global_rect().position)), v(cpt(game.school.get_global_rect().position))])
		var cr: Rect2 = game.btn_cheat.get_global_rect()
		print("CHEAT reef %d | Cheat %s..%s | caption '%s'" % [int(args[i]), v(cpt(cr.position)), v(cpt(cr.end)), game.meta_label.text])
	quit(0)
