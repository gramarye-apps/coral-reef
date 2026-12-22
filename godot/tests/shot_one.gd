extends SceneTree
## One screenshot of a reef at its start: godot --path . --display-driver x11 --script res://tests/shot_one.gd -- <level> <out.png>
func _init() -> void:
	create_timer(40.0).timeout.connect(func() -> void: quit(3))
	_run()
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	root.size = Vector2i(720, 1280)
	var game = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	for i in 4:
		await process_frame
	game.load_level(int(args[0]))
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[1])
	print("school ", game.school.get_global_rect(), " fish ", game.life.fishes.size(), " big ", game.life.fishes.filter(func(f): return f.big).size())
	var big = game.life.fishes.filter(func(f): return f.big)
	for f in big:
		print("big fish pos ", f.pos, " where ", f.where, " facing ", f.facing)
	quit(0)
