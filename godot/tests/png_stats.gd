extends SceneTree
## Colour statistics for a screenshot, for an agent that cannot look at images.
## Run: godot --headless --path . --script res://tests/png_stats.gd -- <image.png> [more.png ...]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	# optional "--region x0,y0,x1,y1" narrows every count to that rectangle, and
	# "--blobs" before the images counts the separate fish there instead
	var region := Rect2i()
	var blobs := false
	while args.size() > 0 and args[0].begins_with("--"):
		if args[0] == "--region":
			var p := (args[1] as String).split(",")
			region = Rect2i(int(p[0]), int(p[1]), int(p[2]) - int(p[0]), int(p[3]) - int(p[1]))
			args = args.slice(2)
		else:
			blobs = args[0] == "--blobs"
			args = args.slice(1)
	var paths := args
	for path in paths:
		var img := Image.load_from_file(path)
		if region.size.x > 0:
			img = img.get_region(region)
		if img == null:
			print(path, " unreadable")
			continue
		img.convert(Image.FORMAT_RGBA8)
		if blobs:
			if region.size.x > 0:
				report_blobs(img, region, path.get_file())
			else:
				print(path.get_file(), " --blobs needs --region")
			continue
		var counts := {}
		var sand := [99999, 99999, -1, -1]  # min x, min y, max x, max y
		var bottom := [99999, 99999, -1, -1]
		var corals := {}
		var w := img.get_width()
		var h := img.get_height()
		for y in h:
			for x in w:
				var c := img.get_pixel(x, y)
				var k := classify(c)
				counts[k] = int(counts.get(k, 0)) + 1
				if k == "sand":
					grow(sand, x, y)
				if k.begins_with("coral"):
					if not corals.has(k):
						corals[k] = [99999, 99999, -1, -1]
					grow(corals[k], x, y)
				if y > h * 0.8 and k != "water":
					grow(bottom, x, y)
		var parts := PackedStringArray()
		for k in counts:
			parts.append("%s=%d" % [k, counts[k]])
		parts.sort()
		print("%s %dx%d %s sand=%s bottom=%s" % [path.get_file(), w, h, " ".join(parts), fmt(sand), fmt(bottom)])
		for k in corals:
			print("   %s %s sig=%s" % [k, fmt(corals[k]), signature(img, corals[k], k)])
	quit(0)


## Separate fish in a region: connected patches that differ from the region's
## most common colour, kept when they hold tang blue or clownfish orange.
func report_blobs(img: Image, region: Rect2i, name: String) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var seen := {}
	var mode := Color.BLACK
	var best := 0
	for i in w * h:
		var c := img.get_pixel(i % w, i / w)
		var k := "%02x%02x%02x" % [int(c.r * 255.0), int(c.g * 255.0), int(c.b * 255.0)]
		seen[k] = int(seen.get(k, 0)) + 1
		if seen[k] > best:
			best = seen[k]
			mode = c
	var mask: Array = []
	mask.resize(w * h)
	for i in w * h:
		var c := img.get_pixel(i % w, i / w)
		mask[i] = absf(c.r - mode.r) + absf(c.g - mode.g) + absf(c.b - mode.b) > 0.15
	var found: Array = []
	for i in w * h:
		if not mask[i]:
			continue
		var stack: Array = [i]
		mask[i] = false
		var box := [w, h, -1, -1]
		var n := 0
		var tang := 0
		var orange := 0
		while stack.size() > 0:
			var p: int = stack.pop_back()
			var px := p % w
			var py := p / w
			var c := img.get_pixel(px, py)
			n += 1
			grow(box, px, py)
			if near(c, "2f6fd6", 0.08):
				tang += 1
			elif c.r > 0.85 and c.g > 0.3 and c.g < 0.75 and c.b < 0.45:
				orange += 1
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var qx := px + dx
					var qy := py + dy
					if qx < 0 or qy < 0 or qx >= w or qy >= h:
						continue
					var q := qy * w + qx
					if mask[q]:
						mask[q] = false
						stack.append(q)
		if tang >= 150 or orange >= 150:
			var kind := "tang" if tang >= 150 and orange < 150 else ("clownfish" if orange >= 150 and tang < 150 else "unknown")
			found.append("%d %s %dx%d at [%d..%d, %d..%d] tang=%d orange=%d" % [box[0], kind, box[2] - box[0] + 1, box[3] - box[1] + 1, box[0] + region.position.x, box[2] + region.position.x, box[1] + region.position.y, box[3] + region.position.y, tang, orange])
	found.sort()
	var tangs := 0
	var clowns := 0
	for line in found:
		if line.contains(" tang "):
			tangs += 1
		elif line.contains(" clownfish "):
			clowns += 1
	var mode_hex := "%02x%02x%02x" % [int(mode.r * 255.0), int(mode.g * 255.0), int(mode.b * 255.0)]
	print("%s background=#%s fish=%d tangs=%d clownfish=%d" % [name, mode_hex, found.size(), tangs, clowns])
	for line in found:
		print("   " + line.substr(line.find(" ") + 1))


## Pixels of one colour class in eight vertical slices of its box: a shape
## signature that changes when a piece is turned or flipped.
func signature(img: Image, b: Array, k: String) -> String:
	if b[2] < 0:
		return "-"
	var out := PackedStringArray()
	var w := maxi(1, b[2] - b[0] + 1)
	for part in 8:
		var n := 0
		var x0: int = b[0] + w * part / 8
		var x1: int = b[0] + w * (part + 1) / 8 - 1
		for x in range(x0, x1 + 1):
			for y in range(b[1], b[3] + 1):
				if classify(img.get_pixel(x, y)) == k:
					n += 1
		out.append(str(n / 100))
	return ",".join(out)


func grow(b: Array, x: int, y: int) -> void:
	b[0] = mini(b[0], x)
	b[1] = mini(b[1], y)
	b[2] = maxi(b[2], x)
	b[3] = maxi(b[3], y)


func fmt(b: Array) -> String:
	return "none" if b[2] < 0 else "[%d..%d, %d..%d]" % [b[0], b[2], b[1], b[3]]


func near(c: Color, hex: String, tol: float) -> bool:
	var t := Color(hex)
	return absf(c.r - t.r) < tol and absf(c.g - t.g) < tol and absf(c.b - t.b) < tol


func classify(c: Color) -> String:
	if near(c, "2f6fd6", 0.2):
		return "tang"  # the big blue fish, before the water test swallows it
	if c.b > c.r * 2.0 and c.b > c.g * 1.2 and c.g > c.r * 1.8:
		return "water"
	if near(c, "a58a57", 0.09) or near(c, "ecd9a8", 0.09) or near(c, "c9ad74", 0.07):
		return "sand"
	var corals := {
		"f6a55c": "coral1", "e8604c": "coral2", "b983ff": "coral3", "2aa198": "coral4",
		"f2cf63": "coral5", "ff7eb6": "coral6", "8e7cc3": "coral7", "7cc6a4": "coral8",
	}
	for hex in corals:
		if near(c, hex, 0.07):
			return corals[hex]
	if near(c, "b3364a", 0.11):
		return "red"  # a piece waiting on a bad spot
	if near(c, "ff9a9a", 0.07):
		return "pinkline"  # the rim of a hole shown red (no fish for it, or holes touching)
	if c.r > 0.9 and c.g > 0.4 and c.g < 0.72 and c.b < 0.4:
		return "fish"
	if c.r > 0.85 and c.g > 0.85 and c.b > 0.85:
		return "white"
	if c.r > 0.85 and c.g > 0.7 and c.b < 0.65:
		return "gold"  # a lit dock button or a selection outline
	if c.r < 0.2 and c.g < 0.2 and c.b < 0.25:
		return "dark"
	return "other"
