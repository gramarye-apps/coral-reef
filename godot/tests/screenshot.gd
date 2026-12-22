extends SceneTree
## Renders the game in a real window and saves three screenshots (start, mid
## game, solved), with pixel statistics because an agent cannot look at images.
## Run: godot --path . --display-driver x11 --script res://tests/screenshot.gd

var game: Control


func _init() -> void:
	create_timer(60.0).timeout.connect(func() -> void: quit(3))
	_run()


func _run() -> void:
	root.size = Vector2i(720, 1280)
	game = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	for i in 4:
		await process_frame
	game.load_level(13)  # a two-fish reef: small board, roomy tray
	await process_frame
	print("CANVAS %s BOARD %s CELL %.0f TRAY_UNIT %.0f TRAY %s DOCK %s STATUS %s" % [game.get_viewport_rect().size, game.board.get_global_rect(), game.board.cell, game.tray.unit, game.tray.get_global_rect(), game.tray.dock_centre("turn"), game.status.get_global_rect()])
	await create_timer(0.3).timeout
	await shot("res://build/shot-start.png")
	var sol: Array = ReefSolver.search(game.reef, game.deal.pieces, {"first": true}).solution.filter(func(mv) -> bool: return mv.has("piece"))
	for i in 3:
		place(sol[i])
	await create_timer(0.3).timeout
	await shot("res://build/shot-mid.png")
	for i in range(3, sol.size()):
		place(sol[i])
	var mid_stats := region_stats("res://build/shot-mid.png", game.board.get_global_rect())
	await create_timer(0.45).timeout
	await shot("res://build/shot-travel.png")
	await create_timer(3.6).timeout
	await shot("res://build/shot-won.png")
	print("won: ", game.won, " banner ", game.banner_row.visible, " coral done ", game.board.coral_done(), " fish home ", game.life.count(ReefFish.Where.HOME), " status: ", game.status.text)
	print("board region before the bloom: ", mid_stats, " after: ", region_stats("res://build/shot-won.png", game.board.get_global_rect()))
	quit(0)


## Mean and spread of brightness inside a rectangle of a saved shot, to show
## that flat tiles became textured coral without looking at the picture.
func region_stats(path: String, region: Rect2) -> String:
	var img := Image.load_from_file(path)
	var r := Rect2i(region)
	var n := 0
	var sum := 0.0
	var sum2 := 0.0
	for y in range(maxi(0, r.position.y), mini(img.get_height(), r.end.y)):
		for x in range(maxi(0, r.position.x), mini(img.get_width(), r.end.x)):
			var c := img.get_pixel(x, y)
			var v := (c.r + c.g + c.b) / 3.0
			n += 1
			sum += v
			sum2 += v * v
	var mean := sum / n
	return "mean %.3f sd %.3f" % [mean, sqrt(maxf(0.0, sum2 / n - mean * mean))]


func place(mv: Dictionary) -> void:
	var pc = game.pieces[mv.piece]
	var x0 := 1 << 30
	var y0 := 1 << 30
	for c in mv.cells:
		x0 = mini(x0, c.x)
		y0 = mini(y0, c.y)
	var cells: Array[Vector2i] = []
	for c in mv.cells:
		cells.append(Vector2i(c.x - x0, c.y - y0))
	pc.cells = cells
	pc.placed = Vector2i(x0, y0)
	game.after_move()


func shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	print(path.get_file(), " ", img.get_size(), " ", stats(img))


## Count pixels by colour class and bound everything that is not the background.
func stats(img: Image) -> String:
	var water := 0
	var sand := 0
	var white := 0
	var orange := 0
	var dark := 0
	var ink := 0
	var other := 0
	var minx := img.get_width()
	var maxx := -1
	var miny := img.get_height()
	var maxy := -1
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var bg := c.b > c.r * 2.0 and c.b > c.g * 1.2 and c.g > c.r * 1.8
			if not bg:
				minx = mini(minx, x)
				maxx = maxi(maxx, x)
				miny = mini(miny, y)
				maxy = maxi(maxy, y)
			if c.r > 0.9 and c.g > 0.8 and c.b < 0.72 and c.g > c.b:
				sand += 1
			elif c.r > 0.9 and c.g > 0.9 and c.b > 0.9:
				white += 1
			elif c.r > 0.9 and c.g > 0.4 and c.g < 0.7 and c.b < 0.4:
				orange += 1
			elif c.r < 0.12 and c.g < 0.12 and c.b < 0.12:
				ink += 1
			elif c.r < 0.25 and c.g < 0.25 and c.b < 0.3:
				dark += 1
			elif bg:
				water += 1
			else:
				other += 1
	return "water=%d sand=%d white=%d orange=%d dark=%d ink=%d other=%d content=[%d..%d, %d..%d]" % [water, sand, white, orange, dark, ink, other, minx, maxx, miny, maxy]
