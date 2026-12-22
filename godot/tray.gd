class_name TrayView
extends Control
## The loose coral pieces at the same scale as the board. Every piece owns a
## square slot that never changes, so placing or turning a piece moves nothing
## else and the board above stays put. A dock in the bottom-right corner (the
## thumb side) holds the Rotate and Flip buttons for the selected piece, each
## with its icon above its name.

const PAD := 8.0
const GAP := 14.0
const DOCK_SIZE := 84.0
const DOCK_GAP := 10.0
const DOCK_RADIUS := 22.0  # square corners would be too sharp, a circle too narrow for a name
const DOCK_NAME := {"turn": "Rotate", "flip": "Flip"}
const DOCK_FONT := 22


## Name shown on a dock button ("Rotate" or "Flip").
func dock_label(action: String) -> String:
	return DOCK_NAME[action]

var game: Control
var unit := 64.0
var layout := {}  # piece index -> square slot Rect2 in local coordinates
var origins := {}  # piece index -> where the piece is drawn inside its slot
var rows: Array = []  # piece indexes per row, as last laid out
var dock := {}  # "turn" / "flip" -> Rect2 in local coordinates


func setup(g: Control) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and game != null and game.reef != null:
		relayout()


func dock_width() -> float:
	return PAD + DOCK_SIZE * 2.0 + DOCK_GAP


## Width the slots wrap in: the canvas minus the page margins (not size.x,
## which is still zero before the first layout).
func tray_width() -> float:
	return game.layout_view().x - 32.0


## Slot side in units: the piece's larger dimension, so any orientation fits.
func slot_side(idx: int) -> int:
	var d := ReefSolver.dims(game.pieces[idx].cells)
	return maxi(d.x, d.y)


## Piece indexes per row at this unit; the last row keeps the dock's corner free.
func compute_rows(u: float) -> Array:
	var w := tray_width()
	var out: Array = [[]]
	var x := PAD
	for idx in game.pieces.size():
		var side := slot_side(idx) * u
		if x + side > w - PAD and x > PAD:
			out.append([])
			x = PAD
		out.back().append(idx)
		x += side + GAP
	var room := w - PAD - dock_width()
	while true:
		var last: Array = out.back()
		var used := PAD
		var keep := 0
		for idx in last:
			var side := slot_side(idx) * u
			if used + side > room and keep > 0:
				break
			used += side + GAP
			keep += 1
		if keep == last.size():
			break
		out.append(last.slice(keep))
		last.resize(keep)
	return out


## Height the tray needs at this unit; rotation cannot change it.
func measure(u: float) -> float:
	var h := PAD
	var first := true
	for row in compute_rows(u):
		if not first:
			h += GAP
		first = false
		var row_h := 0.0
		for idx in row:
			row_h = maxf(row_h, slot_side(idx) * u)
		h += row_h
	return h + PAD


func relayout() -> void:
	layout.clear()
	origins.clear()
	rows = compute_rows(unit)
	var w := tray_width()
	var y := PAD
	for row in rows:
		var x := PAD
		var row_h := 0.0
		for idx in row:
			var side := slot_side(idx) * unit
			layout[idx] = Rect2(Vector2(x, y), Vector2(side, side))
			var d := ReefSolver.dims(game.pieces[idx].cells)
			origins[idx] = Vector2(x + (side - d.x * unit) / 2.0, y + (side - d.y * unit) / 2.0)
			x += side + GAP
			row_h = maxf(row_h, side)
		y += row_h + GAP
	var h := y - GAP + PAD
	if custom_minimum_size.y != h:
		custom_minimum_size = Vector2(0, h)
	var dy := h - PAD - DOCK_SIZE
	dock = {
		"flip": Rect2(Vector2(w - PAD - DOCK_SIZE, dy), Vector2.ONE * DOCK_SIZE),
		"turn": Rect2(Vector2(w - PAD - DOCK_SIZE - DOCK_GAP - DOCK_SIZE, dy), Vector2.ONE * DOCK_SIZE),
	}
	queue_redraw()


## Where a piece is drawn, in local coordinates.
func piece_origin(idx: int) -> Vector2:
	if not origins.has(idx):
		relayout()
	return origins[idx]


## Centre of a dock button in global coordinates ("turn" or "flip").
func dock_centre(action: String) -> Vector2:
	return get_global_transform() * ((dock[action] as Rect2).get_center())


## "turn" or "flip" when the local point is on a dock button, else "".
func dock_at(local: Vector2) -> String:
	for action in dock:
		if (dock[action] as Rect2).has_point(local):
			return action
	return ""


func piece_at(local: Vector2) -> int:
	for idx in layout:
		var pc = game.pieces[idx]
		if pc.placed == null and pc.resting == null and (layout[idx] as Rect2).has_point(local):
			return idx
	return -1


func _draw() -> void:
	if game == null or game.reef == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.14), 12.0)
	var slot := StyleBoxFlat.new()
	slot.bg_color = Color(0, 0, 0, 0.12)
	slot.set_corner_radius_all(10)
	for idx in layout:
		draw_style_box(slot, layout[idx])
		var pc = game.pieces[idx]
		if pc.placed != null or pc.resting != null:
			continue
		var o: Vector2 = origins[idx]
		CoralDraw.piece(self, pc.cells, o, unit, pc.color)
		if idx == game.selected or idx == game.hint_piece:
			var a := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0) if idx == game.hint_piece else 1.0
			CoralDraw.outline(self, pc.cells, o, unit, Color(1, 0.95, 0.69, a), 4.0)
	if dock.is_empty():
		return
	# the dock: dim until a piece is selected, lit for the selected piece
	var active: bool = game.selected >= 0  # lit for any selected piece: on the reef it turns in place
	var held: bool = game.drag != null and game.drag.moved and game.drag.idx >= 0
	var lit: bool = active or held or not game.hint_cells.is_empty() and game.hint_piece >= 0
	var a_dock := 1.0 if lit else 0.4
	for action in dock:
		var r: Rect2 = dock[action]
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.14, 0.32, 0.47, 0.95 if lit else 0.6)
		sb.set_corner_radius_all(int(DOCK_RADIUS))
		sb.set_border_width_all(3)
		sb.border_color = Color(0.95, 0.85, 0.5, 1.0) if lit else Color(0.6, 0.8, 0.95, 0.3)
		draw_style_box(sb, r)
		# the icon above the middle, the button's name under it
		var c := r.get_center()
		var ink := Color(1, 1, 1, a_dock)
		var at := c + Vector2(0.0, -14.0)
		if action == "turn":
			CoralDraw.icon_turn(self, at, 15.0, ink)
		else:
			CoralDraw.icon_flip(self, at, 15.0, ink)
		draw_string(get_theme_font("font", "Label"), Vector2(r.position.x, c.y + 31.0), dock_label(action), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, DOCK_FONT, ink)
