class_name CoralDraw
extends RefCounted
## Shared vector drawing for the board and the tray: coral pieces, outlines
## and a clownfish, so no emoji font is needed.

const INK := Color(0.16, 0.1, 0.05)
const BODY := Color("ff8a3d")
const FIN := Color("e8702a")
const BAND := Color("fff6e8")
static var _styles := {}


static func _style(color: Color, unit: float, alpha: float, border := 0, border_color := Color.WHITE) -> StyleBoxFlat:
	var key := "%s|%.0f|%.2f|%d|%s" % [color.to_html(), unit, alpha, border, border_color.to_html()]
	if not _styles.has(key):
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(color.r, color.g, color.b, color.a * alpha)
		sb.set_corner_radius_all(maxi(2, int(unit * 0.2)))
		if border > 0:
			sb.set_border_width_all(border)
			sb.border_color = border_color
		_styles[key] = sb
	return _styles[key]


## One coral piece: every unit a rounded tile with a light rim, like the web game.
static func piece(canvas: CanvasItem, cells: Array, origin: Vector2, unit: float, color: Color, alpha := 1.0) -> void:
	var sb := _style(color, unit, alpha, maxi(1, int(unit * 0.04)), Color(1, 1, 1, 0.3 * alpha))
	sb.shadow_color = Color(0, 0, 0, 0.22 * alpha)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 2)
	for c in cells:
		var r := Rect2(origin + Vector2(c.x, c.y) * unit + Vector2(1.5, 1.5), Vector2.ONE * (unit - 3.0))
		canvas.draw_style_box(sb, r)


## A dashed rim around every unit of a piece: where Cheat shows it has to go.
static func dashed(canvas: CanvasItem, cells: Array, origin: Vector2, unit: float, color: Color, width: float, dash: float) -> void:
	for c in cells:
		var r := Rect2(origin + Vector2(c.x, c.y) * unit + Vector2.ONE * 3.0, Vector2.ONE * (unit - 6.0))
		canvas.draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), color, width, dash)
		canvas.draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, color, width, dash)
		canvas.draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), color, width, dash)
		canvas.draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, color, width, dash)


## Trace the outer edge of a piece (the unit sides no other unit shares).
static func outline(canvas: CanvasItem, cells: Array, origin: Vector2, unit: float, color: Color, width: float) -> void:
	var setmap := {}
	for c in cells:
		setmap[c] = true
	for c in cells:
		var tl := origin + Vector2(c.x, c.y) * unit
		if not setmap.has(c + Vector2i(1, 0)):
			canvas.draw_line(tl + Vector2(unit, 0), tl + Vector2(unit, unit), color, width)
		if not setmap.has(c + Vector2i(-1, 0)):
			canvas.draw_line(tl, tl + Vector2(0, unit), color, width)
		if not setmap.has(c + Vector2i(0, 1)):
			canvas.draw_line(tl + Vector2(0, unit), tl + Vector2(unit, unit), color, width)
		if not setmap.has(c + Vector2i(0, -1)):
			canvas.draw_line(tl, tl + Vector2(unit, 0), color, width)


static func ellipse(canvas: CanvasItem, center: Vector2, rx: float, ry: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 28:
		var a := TAU * i / 28.0
		points.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	canvas.draw_colored_polygon(points, color)


## A vertical stripe across the body between two fractions of its half-width.
static func _band(canvas: CanvasItem, center: Vector2, rx: float, ry: float, xa: float, xb: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 9:
		var t := xa + (xb - xa) * i / 8.0
		points.append(center + Vector2(t * rx, -ry * sqrt(maxf(0.0, 1.0 - t * t))))
	for i in 9:
		var t := xb - (xb - xa) * i / 8.0
		points.append(center + Vector2(t * rx, ry * sqrt(maxf(0.0, 1.0 - t * t))))
	canvas.draw_colored_polygon(points, color)


## A circular arrow, clockwise: the "turn" icon.
static func icon_turn(canvas: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	canvas.draw_arc(center, r, -0.9, 4.2, 28, color, 5.0, true)
	var tip := center + Vector2(cos(4.2), sin(4.2)) * r
	var tangent := Vector2(-sin(4.2), cos(4.2))
	var side := Vector2(cos(4.2), sin(4.2))
	canvas.draw_colored_polygon(PackedVector2Array([
		tip + tangent * 11.0, tip - tangent * 5.0 + side * 10.0, tip - tangent * 5.0 - side * 10.0,
	]), color)


## Two opposing arrows: the "flip" icon.
static func icon_flip(canvas: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	var t := r * 0.18
	var y := r * 0.42
	canvas.draw_line(center + Vector2(-r, -y), center + Vector2(r * 0.5, -y), color, t)
	canvas.draw_colored_polygon(PackedVector2Array([
		center + Vector2(r, -y), center + Vector2(r * 0.4, -y - r * 0.42), center + Vector2(r * 0.4, -y + r * 0.42),
	]), color)
	canvas.draw_line(center + Vector2(r, y), center + Vector2(-r * 0.5, y), color, t)
	canvas.draw_colored_polygon(PackedVector2Array([
		center + Vector2(-r, y), center + Vector2(-r * 0.4, y - r * 0.42), center + Vector2(-r * 0.4, y + r * 0.42),
	]), color)


## Angle of the tail from its joint: straight back on average, wagging to and
## fro by up to a quarter radian, further the faster the fish swims. The tail
## used to swing right round, which carried it far outside the fish's outline
## and through the fins of the fish beside it.
static func tail_angle(wag: float, speed: float) -> float:
	return PI + sin(wag) * (0.12 + 0.12 * clampf(speed, 0.0, 1.0))


const TANG_BODY := Color("2f6fd6")
const TANG_FIN := Color("ffd23f")
const TANG_BAND := Color("14213d")

## A fish with a swinging tail, a glancing eye and a tilt. `facing` is 1 or
## -1, `lean` tilts the body, `wag` swings the tail, `eye` offsets the pupil,
## `speed` stretches the body and `scale` pops it. kind 0 is the clownfish,
## kind 1 the blue tang.
static func fish_ex(canvas: CanvasItem, pos: Vector2, size: float, alpha: float, facing: float, lean: float, wag: float, eye: Vector2, speed: float, scale := 1.0, kind := 0) -> void:
	if alpha <= 0.0:
		return
	var s := size * scale
	var stretch := 1.0 + 0.1 * speed
	canvas.draw_set_transform(pos, lean, Vector2(facing * stretch, 1.0 / sqrt(stretch)))
	var rx := s * 0.5
	var ry := s * 0.3
	var ink := Color(INK, alpha)
	var body := Color(BODY if kind == 0 else TANG_BODY, alpha)
	var fin := Color(FIN if kind == 0 else TANG_FIN, alpha)
	var band := Color(BAND if kind == 0 else TANG_BAND, alpha)
	var joint := Vector2(-rx * 0.78, 0.0)
	var a := tail_angle(wag, speed)
	var dir := Vector2(cos(a), sin(a))
	var perp := Vector2(-dir.y, dir.x)
	var tip := joint + dir * rx * 0.72
	var tail := PackedVector2Array([joint, tip + perp * ry * 0.9, tip + dir * rx * 0.1, tip - perp * ry * 0.9])
	canvas.draw_colored_polygon(tail, fin)
	var closed := PackedVector2Array(tail)
	closed.append(tail[0])
	canvas.draw_polyline(closed, ink, 2.5, true)
	ellipse(canvas, Vector2(0.0, 1.5), rx + 1.5, ry + 1.5, ink)
	ellipse(canvas, Vector2.ZERO, rx, ry, body)
	var fl := sin(wag) * rx * 0.06
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2(-rx * 0.1, -ry * 0.8), Vector2(rx * 0.35 + fl, -ry * 1.02), Vector2(rx * 0.2, -ry * 0.4),
	]), fin)
	canvas.draw_colored_polygon(PackedVector2Array([
		Vector2(-rx * 0.1, ry * 0.8), Vector2(rx * 0.35 - fl, ry * 1.02), Vector2(rx * 0.2, ry * 0.4),
	]), fin)
	if kind == 0:
		for pair in [[0.16, 0.44], [-0.5, -0.2]]:
			_band(canvas, Vector2.ZERO, rx + 0.5, ry + 0.5, pair[0] - 0.035, pair[1] + 0.035, ink)
			_band(canvas, Vector2.ZERO, rx, ry, pair[0], pair[1], band)
	else:
		_band(canvas, Vector2.ZERO, rx, ry, 0.1, 0.36, band)  # the tang's black mark
		_band(canvas, Vector2.ZERO, rx, ry, -0.62, -0.5, band)
	var eye_at := Vector2(rx * 0.7, -ry * 0.2)
	canvas.draw_circle(eye_at, s * 0.1, Color(BAND, alpha))
	canvas.draw_circle(eye_at + eye * s * 0.04, s * 0.055, ink)
	canvas.draw_circle(eye_at + eye * s * 0.04 + Vector2(-s * 0.015, -s * 0.015), s * 0.016, Color(1, 1, 1, alpha))
	canvas.draw_line(Vector2(rx * 0.9, ry * 0.18), Vector2(rx * 0.99, ry * 0.26), ink, 2.0, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A clownfish facing right. `appear` runs 0 to 1 as it swims into its hole.
static func fish(canvas: CanvasItem, center: Vector2, size: float, alpha: float, appear := 1.0, dir := Vector2.ZERO, phase := 0.0, time := 0.0) -> void:
	var pos := center + dir * (1.0 - appear) * size * 1.6
	pos.y += sin(time * 2.4 + phase) * size * 0.03
	fish_ex(canvas, pos, size, alpha, 1.0, 0.0, sin(time * 6.0 + phase) * 1.2, Vector2.ZERO, 0.35, 0.3 + 0.7 * appear)


static func hash01(x: int, y: int, k: int) -> float:
	var n := sin(float(x * 374761393 + y * 668265263 + k * 1274126177)) * 43758.5453
	return n - floor(n)


## A finished piece as a living coral: rounded mounds, polyps that pop up one
## after another, and tufts that grow from the free edges and sway.
static func coral(canvas: CanvasItem, cells: Array, origin: Vector2, unit: float, color: Color, growth: float, time: float) -> void:
	if growth <= 0.0:
		return
	var light := color.lightened(0.32)
	var lighter := color.lightened(0.6)
	var dark := color.darkened(0.32)
	var setmap := {}
	for c in cells:
		setmap[c] = true
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for c in cells:
		var tl := origin + Vector2(c.x, c.y) * unit
		for d in dirs:
			if setmap.has(c + d):
				continue
			for k in 2:
				var h1 := hash01(c.x, c.y, (d.x * 3 + d.y * 7 + 10) * 10 + k)
				var h2 := hash01(c.y, c.x, (d.x * 5 + d.y * 11 + 20) * 10 + k)
				var g := clampf((growth - 0.4 - 0.25 * h1) / 0.35, 0.0, 1.0)
				if g <= 0.0:
					continue
				var along := 0.25 + 0.5 * h2
				var base: Vector2
				var out: Vector2
				if d.x == 1:
					base = tl + Vector2(unit, along * unit)
					out = Vector2(1, 0)
				elif d.x == -1:
					base = tl + Vector2(0, along * unit)
					out = Vector2(-1, 0)
				elif d.y == 1:
					base = tl + Vector2(along * unit, unit)
					out = Vector2(0, 1)
				else:
					base = tl + Vector2(along * unit, 0)
					out = Vector2(0, -1)
				var sway := sin(time * 1.6 + h1 * 9.0 + base.x * 0.05) * 0.25
				var ang := out.angle() + sway + (h1 - 0.5) * 0.6
				var length := unit * (0.2 + 0.26 * h2) * g
				var tip := base + Vector2(cos(ang), sin(ang)) * length
				canvas.draw_line(base, tip, dark, 5.0, true)
				canvas.draw_circle(tip, (3.5 + 2.5 * h1) * g, light)
				canvas.draw_circle(tip, 1.8 * g, lighter)
	for c in cells:
		var centre := origin + Vector2(c.x + 0.5, c.y + 0.5) * unit
		var mg := clampf(growth / 0.4, 0.0, 1.0)
		if mg * unit > 4.0:  # a sliver would not triangulate
			ellipse(canvas, centre + Vector2(0, 2), unit * 0.47 * mg, unit * 0.45 * mg, dark)
			ellipse(canvas, centre, unit * 0.47 * mg, unit * 0.44 * mg, color)
		for k in 6:
			var h1 := hash01(c.x * 10 + k, c.y, 3)
			var h2 := hash01(c.x, c.y * 10 + k, 5)
			var h3 := hash01(c.x + k, c.y + k, 7)
			var g := clampf((growth - 0.15 - 0.45 * h3) / 0.4, 0.0, 1.0)
			if g <= 0.0:
				continue
			var pc := centre + Vector2((h1 - 0.5) * unit * 0.62, (h2 - 0.5) * unit * 0.56)
			var pulse := 1.0 + 0.08 * sin(time * 2.0 + h1 * 12.0)
			var pr := unit * (0.08 + 0.07 * h3) * g * pulse
			canvas.draw_circle(pc + Vector2(0, 1.5), pr, Color(dark, 0.75))
			canvas.draw_circle(pc, pr, light)
			canvas.draw_circle(pc + Vector2(-pr * 0.3, -pr * 0.3), pr * 0.45, lighter)
