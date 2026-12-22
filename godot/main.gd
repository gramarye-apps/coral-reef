extends Control
## Reef: drag coral onto a seeded reef so every fish gets its own hole.
## Touch-first: a tap selects, the toolbar turns a piece, a tap or drag places it.

const SAVE_PATH := "user://reef.cfg"
const DRAG_SLOP := 14.0
const HOLD_MS := 450  # hold still this long while carrying a piece to flip it in hand
const LONG_TAP_MS := 550  # a press held this long without moving flips when it ends
const EDGE_GRAB := 0.45  # fraction of a cell within which a piece can be caught from beside it
const CORAL_BANNER_DELAY := 2.6  # let the fish settle and the coral bloom first
const SOLVE_BUDGET_MS := 1500
const COLORS := ["f6a55c", "e8604c", "b983ff", "2aa198", "f2cf63", "ff7eb6", "8e7cc3", "7cc6a4"]
const MUTED := Color(0.66, 0.8, 0.88)
const BUTTON_H := 84.0
const STATUS_H := 82.0  # room for two lines of status text, so its height never changes mid-game
const STRIP_H := 104.0  # the school swims in two rows, so the tangs fit beside the clownfish
const CELL_MAX := 84.0



class Piece:
	var name := ""
	var cells: Array[Vector2i] = []
	var placed = null  # Vector2i corner on the reef, or null while in the tray
	var resting = null  # Vector2i where a piece dropped on a bad spot waits, shown red
	var color := Color.WHITE

	func dims() -> Vector2i:
		return ReefSolver.dims(cells)


var deals: ReefDeals
var reef: ReefSolver.Reef
var deal := {}
var pieces: Array = []
var history: Array = []
var analysis := {"cell_state": PackedStringArray(), "homes": [], "homed": 0, "win": false, "shared": false, "too_many": false, "all_placed": false}
var selected := -1
var won := false
var finishable = null  # true, false, or null while unknown
var shared := false
var hint_cells := {}  # Vector2i -> true
var hint_piece := -1
var level := 1
var fish_override := 0
var token := 0  # bumps on every new deal, so stale solver results are dropped
var move_token := 0  # bumps on every move
var task := -1  # pending WorkerThreadPool task
var task_box := {}  # the worker drops its result here
var task_kind := ""
var task_move := -1
var task_token := -1
var drag = null
var life: ReefLife  # the fish of the current reef
var fish_layer: FishLayer
var won_clock := -1.0  # life.clock when the reef was completed
var cheat: Array = []  # the whole answer from here, every move of it, while Cheat shows it
var cheat_holes := {}  # the squares of those answers' holes, Vector2i -> true
var layout_size := Vector2.ZERO  # set by tests to lay out for another canvas size
var last_tap_piece := -1
var last_tap_ms := -10000

var board: BoardView
var tray: TrayView
var status: Label
var banner: PanelContainer
var banner_row: MarginContainer
var banner_text: Label
var level_label: Label
var meta_label: Label
var school: SchoolView
var btn_prev: Button
var btn_next: Button
var btn_fish_down: Button
var btn_fish_up: Button
var btn_hint: Button
var btn_cheat: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # let presses reach _unhandled_input
	life = ReefLife.new()
	life.setup(self)
	var ui_theme := Theme.new()
	ui_theme.default_font_size = 26
	theme = ui_theme
	deals = ReefDeals.new()
	_build_ui()
	load_level(int(_load_save().get_value("game", "level", 1)))


func _process(delta: float) -> void:
	if life != null and reef != null:
		life.update(delta)
		school.queue_redraw()
		fish_layer.queue_redraw()
		if won and not banner_row.visible and life.clock - won_clock >= CORAL_BANNER_DELAY:
			show_banner()
	if banner_row != null and banner_row.visible:
		_fit_banner()
	if drag != null and drag.idx >= 0 and not won:
		var now := Time.get_ticks_msec()
		if drag.moved:
			if now - int(drag.last_ms) >= HOLD_MS:
				drag.last_ms = now
				_flip_held()
		elif now - int(drag.pressed_ms) >= LONG_TAP_MS:
			drag.long = true  # a deliberate press-and-hold flips when the finger lifts
	if task >= 0 and WorkerThreadPool.is_task_completed(task):
		WorkerThreadPool.wait_for_task_completion(task)
		var res = task_box.get("result", {})
		task_box = {}
		var kind := task_kind
		var move := task_move
		var tok := task_token
		task = -1
		if tok == token:
			_on_solved(res, kind, move)


# ---- interface ----
func _label(text: String, font_size: int, muted := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	if muted:
		l.add_theme_color_override("font_color", MUTED)
	return l


## A button tall enough for a thumb: BUTTON_H canvas px is 48 dp on a 720-wide canvas.
func _button(text: String, pressed: Callable, min_width := 84.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(min_width, BUTTON_H)
	b.add_theme_font_size_override("font_size", 30)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.14, 0.32, 0.47, 0.92)
		if state == "hover":
			sb.bg_color = Color(0.2, 0.42, 0.58, 0.96)
		elif state == "pressed":
			sb.bg_color = Color(0.09, 0.22, 0.34)
		elif state == "disabled":
			sb.bg_color = Color(0.1, 0.2, 0.3, 0.5)
		sb.set_corner_radius_all(16)
		sb.set_border_width_all(2)
		sb.border_color = Color(0.6, 0.8, 0.95, 0.35) if state != "disabled" else Color(0.5, 0.6, 0.7, 0.15)
		sb.content_margin_left = 16.0
		sb.content_margin_right = 16.0
		sb.content_margin_top = 14.0
		sb.content_margin_bottom = 14.0
		b.add_theme_stylebox_override(state, sb)
	b.pressed.connect(pressed)
	return b


## Wide enough for the longest reef caption, so ◀ and ▶ stay under the thumb
## when the caption changes from reef to reef.
func title_width() -> float:
	var font: Font = get_theme_font("font", "Label")
	var widest := 0.0
	for text in ["tight · 1 ways", "snug · 2999 ways", "roomy · 3000+ ways", "roomy · 12345+ ways"]:
		widest = maxf(widest, font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	return maxf(190.0, ceilf(widest) + 6.0)


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	return row


## Everything is pinned from the top and the tray keeps a fixed height during a
## reef, so the board never shifts while pieces come and go.
func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	var gt := GradientTexture2D.new()
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color("1a6c9c"), Color("0a3357")])
	gt.gradient = grad
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 1.0)
	bg.texture = gt
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 16)
	add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var row1 := _row()
	btn_prev = _button("◀", func() -> void: load_level(level - 1))
	level_label = _label("Reef 1", 34)
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meta_label = _label("", 22, true)
	meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var title := VBoxContainer.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.custom_minimum_size.x = title_width()
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	title.add_child(level_label)
	title.add_child(meta_label)
	btn_next = _button("▶", func() -> void: load_level(level + 1))
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_hint = _button("Hint", func() -> void: hint())
	btn_cheat = _button("Cheat", cheat_tapped)
	btn_cheat.toggle_mode = true  # lit while the answer is showing
	for state in ["pressed", "hover_pressed"]:
		var lit: StyleBoxFlat = (btn_cheat.get_theme_stylebox("normal") as StyleBoxFlat).duplicate()
		lit.bg_color = Color(0.96, 0.65, 0.36, 0.42)
		lit.border_color = Color(0.96, 0.65, 0.36, 1.0)
		btn_cheat.add_theme_stylebox_override(state, lit)
	for n in [btn_prev, title, btn_next, spacer, btn_hint, btn_cheat]:
		row1.add_child(n)
	vbox.add_child(row1)

	var row3 := _row()
	btn_fish_down = _button("−", func() -> void: step_fish(-1))
	school = SchoolView.new()
	school.setup(self)
	school.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	school.custom_minimum_size = Vector2(0, STRIP_H)
	btn_fish_up = _button("+", func() -> void: step_fish(1))
	for n in [btn_fish_down, school, btn_fish_up]:
		row3.add_child(n)
	vbox.add_child(row3)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board = BoardView.new()
	board.setup(self)
	center.add_child(board)
	vbox.add_child(center)

	# Whatever room a reef leaves over goes here, between the board and the
	# status, so the tray and its dock always sit at the bottom edge whatever
	# the reef's size. The board stays pinned under the top rows.
	var bottom_gap := Control.new()
	bottom_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(bottom_gap)

	status = _label("", 28)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.custom_minimum_size = Vector2(0, STATUS_H)
	vbox.add_child(status)

	tray = TrayView.new()
	tray.setup(self)
	vbox.add_child(tray)

	# the win banner: a full-width strip pinned above the bottom edge, so its
	# place does not depend on when its text was measured
	fish_layer = FishLayer.new()
	fish_layer.setup(self)
	add_child(fish_layer)
	fish_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	banner = PanelContainer.new()
	banner.visible = false
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 18)
	banner_text = _label("", 28)
	bh.add_child(banner_text)
	bh.add_child(_button("Next reef →", func() -> void: load_level(level + 1)))
	banner.add_child(bh)
	banner_row = MarginContainer.new()
	banner_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_row.add_theme_constant_override("margin_bottom", 36)
	banner_row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	banner_row.offset_left = 0.0
	banner_row.offset_right = 0.0
	banner_row.offset_bottom = 0.0
	banner_row.visible = false
	var banner_center := CenterContainer.new()
	banner_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_center.add_child(banner)
	banner_row.add_child(banner_center)
	add_child(banner_row)


## Keep the bottom strip exactly as tall as the banner it holds.
func _fit_banner() -> void:
	banner_row.offset_top = -banner_row.get_combined_minimum_size().y


func show_banner() -> void:
	banner_text.text = "Reef %d complete · %d fish at home" % [level, fish_total()]
	banner.visible = true
	banner_row.visible = true
	_fit_banner()


func tang_help() -> String:
	var tangs: String = "Blue tangs need two squares" if big_count() > 1 else "The blue tang needs two squares"
	return "House %d fish. %s together. Tap a piece, then a square." % [fish_total(), tangs]


func set_status(text: String, warn := false) -> void:
	status.text = text
	status.remove_theme_color_override("font_color")
	if warn:
		status.add_theme_color_override("font_color", Color("ffb3b3"))


func update_status() -> void:
	var left := 0
	for pc in pieces:
		if pc.placed == null:
			left += 1
	if won:
		set_status("Reef %d complete! All %d fish are home." % [level, fish_total()])
	elif analysis.get("too_many", false):
		set_status("There are more holes than fish. Cover one of the red holes.", true)
	elif shared:
		set_status("Those cells would be one shared hole. Fish need separate holes.", true)
	elif resting_count() > 0:
		set_status("A red piece does not fit where it is. Tap a square to move it there, or drag it.")
	elif not cheat.is_empty() and hint_cells.is_empty() and hint_piece < 0:
		set_status("Put each piece on its outline. The fish take the holes that are left.")
	elif hint_cells.is_empty() and hint_piece < 0:
		if reef == null or deal.is_empty():
			set_status("That reef could not be dealt. Try another number.", true)
		elif left == pieces.size():
			set_status(tang_help() if big_count() > 0 else "House %d fish. Tap a piece, tap again to turn it, hold to flip, then tap a square." % fish_total())
		else:
			set_status("%d piece%s left · %d fish still need a home" % [left, "" if left == 1 else "s", fish_total() - homed_count()])


func update_buttons() -> void:
	var idx: int = drag.idx if (drag != null and drag.moved and drag.idx >= 0) else selected
	var has := idx >= 0 and idx < pieces.size()
	var pc_now = pieces[idx] if has else null
	# a piece goes back to the tray by dragging it off the reef; there is no
	# button row for undo, reset or take back any more
	btn_hint.disabled = won or deal.is_empty()
	btn_cheat.disabled = won or deal.is_empty()
	btn_cheat.set_pressed_no_signal(not cheat.is_empty())
	var fish := current_fish()
	btn_fish_down.disabled = deal.is_empty() or fish <= ReefDeals.FISH_MIN
	btn_fish_up.disabled = deal.is_empty() or fish >= ReefDeals.FISH_MAX


func has_placed() -> bool:
	for pc in pieces:
		if pc.placed != null or pc.resting != null:
			return true
	return false


## Count of pieces waiting on a bad spot, shown red.
func resting_count() -> int:
	var n := 0
	for pc in pieces:
		if pc.placed == null and pc.resting != null:
			n += 1
	return n


## Keep a waiting piece touching the reef, however far off it was dropped.
func clamp_rest(pc: Piece, spot: Vector2i) -> Vector2i:
	var d := pc.dims()
	return Vector2i(clampi(spot.x, -(d.x - 1), reef.nc - 1), clampi(spot.y, -(d.y - 1), reef.nr - 1))


# ---- geometry ----
## Fish in this reef: the deal's count, whatever the size of each one.
func fish_total() -> int:
	return int(deal.get("fish", 0))


## Fish that need two touching squares (one or none).
func big_count() -> int:
	return int(deal.get("big", 0))


## Uncovered squares once every piece is placed: one per fish, two for a big one.
func hole_squares() -> int:
	var area := 0
	for pc in pieces:
		area += pc.cells.size()
	return (reef.n if reef != null else 0) - area


## Fish whose home is already sealed (or all of them once the reef is complete).
func homed_count() -> int:
	return int(analysis.get("homed", 0))


func occ_index() -> PackedInt32Array:
	var occ := PackedInt32Array()
	occ.resize(reef.n)
	occ.fill(-1)
	for idx in pieces.size():
		var pc: Piece = pieces[idx]
		if pc.placed == null:
			continue
		for c in pc.cells:
			occ[reef.at(pc.placed.x + c.x, pc.placed.y + c.y)] = idx
	return occ


## Can piece idx, with these cells, sit with its corner at (x0, y0)?
func can_place(idx: int, cells: Array, x0: int, y0: int) -> bool:
	var occ := occ_index()
	for c in cells:
		var i := reef.at(x0 + c.x, y0 + c.y)
		if i < 0 or (occ[i] >= 0 and occ[i] != idx):
			return false
	return true


## Pick one unit for the board and the tray: as large as width, a cap and the
## height left over by the button rows allow, and the same for both whenever it
## fits. On a short screen the reef gives up its size before the tray's pieces
## get too small to handle; on a very short one both shrink as far as they must.
## Canvas the layout is computed for; tests set it to a phone's size.
func layout_view() -> Vector2:
	return layout_size if layout_size.x > 0.0 else get_viewport_rect().size


func fit_board() -> void:
	var view := layout_view()
	var w := view.x - 32.0
	var fixed := BUTTON_H + STRIP_H + STATUS_H + 4.0 * 12.0 + 32.0  # the reef row, the school strip, the status, the margins
	var avail := view.y - fixed
	var wide := minf(CELL_MAX, floorf(w / reef.nc))
	# 1. The same unit on the reef and in the tray, as large as the height allows
	var cell := wide
	while cell > 56.0 and reef.nr * cell + tray.measure(cell) + 12.0 > avail:
		cell -= 2.0
	var tray_unit := cell
	if reef.nr * cell + tray.measure(cell) + 12.0 > avail:
		# 2. A short screen: the reef gives up its size two pixels at a time
		#    before the tray's pieces get too small to handle
		cell = wide
		tray_unit = 0.0
		while tray_unit == 0.0 and cell >= 48.0:
			tray_unit = 56.0
			while tray_unit >= 40.0 and reef.nr * cell + tray.measure(tray_unit) + 12.0 > avail:
				tray_unit -= 2.0
			if tray_unit < 40.0:
				tray_unit = 0.0
				cell -= 2.0
		if tray_unit == 0.0:
			# 3. A very short screen: both as small as they must be
			cell = 48.0
			tray_unit = 38.0
			while tray_unit > 26.0 and reef.nr * cell + tray.measure(tray_unit) + 12.0 > avail:
				tray_unit -= 2.0
	tray.unit = tray_unit
	board.set_cell(cell)


func refresh() -> void:
	analysis = analyse()
	shared = analysis.shared and not won
	life.sync()
	tray.relayout()
	board.queue_redraw()
	tray.queue_redraw()
	update_buttons()


## Classify the uncovered reef cells: which pockets no loose piece can reach
## (holes from now on) and whether any holes would touch.
func fits_inside(cells: Array, remaining: Array) -> bool:
	var in_set := {}
	for i in cells:
		in_set[i] = true
	for pc in remaining:
		for o in ReefSolver.orientations(pc.cells):
			for i in cells:
				var p := reef.cells[i]
				for k in o.size():
					var x0: int = p.x - o[k].x
					var y0: int = p.y - o[k].y
					var ok := true
					for c in o:
						var j := reef.at(x0 + c.x, y0 + c.y)
						if j < 0 or not in_set.has(j):
							ok = false
							break
					if ok:
						return true
	return false


func analyse() -> Dictionary:
	var occ := occ_index()
	var seen := PackedByteArray()
	seen.resize(reef.n)
	var regions: Array = []
	for i in reef.n:
		if occ[i] >= 0 or seen[i] == 1:
			continue
		var cells: Array = []
		var stack: Array = [i]
		seen[i] = 1
		while not stack.is_empty():
			var c: int = stack.pop_back()
			cells.append(c)
			for j in reef.nb4[c]:
				if occ[j] < 0 and seen[j] == 0:
					seen[j] = 1
					stack.append(j)
		regions.append(cells)
	var remaining: Array = []
	for pc in pieces:
		if pc.placed == null:
			remaining.append(pc)
	var all_placed := remaining.is_empty()
	var sealed: Array = []
	for cells in regions:
		sealed.append(all_placed or not fits_inside(cells, remaining))
	var owner := PackedInt32Array()
	owner.resize(reef.n)
	owner.fill(-1)
	for k in regions.size():
		for i in regions[k]:
			owner[i] = k
	# Which sealed pockets could be a hole at all: one square or a pair, and
	# touching no other sealed pocket (holes may not touch, even at a corner)
	var shape: Array = []
	for k in regions.size():
		shape.append(sealed[k] and regions[k].size() <= 2)
	for k in regions.size():
		if not sealed[k]:
			continue
		for i in regions[k]:
			for j in reef.nb8[i]:
				if owner[j] >= 0 and owner[j] != k and sealed[owner[j]]:
					shape[k] = false
	# A pocket is a home only while a fish of its size still needs one, so a
	# finished board houses every fish. A hole with no fish left to fill it is
	# as bad as a touching one: covering the reef with single squares alone
	# must not count as a win while a tang is still waiting for a pair.
	var bad := {}
	var touch := false
	var too_many := false
	var homes: Array = []
	var valid: Array = []
	var big_left := big_count()
	var small_left := fish_total() - big_count()
	for k in regions.size():
		var ok := false
		if sealed[k] and shape[k]:
			if regions[k].size() == 1 and small_left > 0:
				small_left -= 1
				ok = true
			elif regions[k].size() == 2 and big_left > 0:
				big_left -= 1
				ok = true
		valid.append(ok)
		if not sealed[k]:
			continue
		if ok:
			var squares: Array[Vector2i] = []
			for i in regions[k]:
				squares.append(reef.cells[i])
			homes.append({"cells": squares, "big": squares.size() == 2})
		else:
			if shape[k]:
				too_many = true  # a fine hole, but no fish left to fill it
			else:
				touch = true  # too big for one fish, or touching another hole
			for i in regions[k]:
				bad[i] = true
	var state := PackedStringArray()
	state.resize(reef.n)
	for k in regions.size():
		for i in regions[k]:
			if bad.has(i):
				state[i] = "bad"
			elif valid[k]:
				state[i] = "claimed"
			else:
				state[i] = "open"
	return {
		"cell_state": state,
		"homes": homes,
		"homed": homes.size(),
		"win": all_placed and bad.is_empty() and homes.size() == fish_total(),
		"shared": touch,
		"too_many": too_many,
		"all_placed": all_placed,
	}


# ---- moves ----
func _snapshot() -> Array:
	var snap: Array = []
	for pc in pieces:
		snap.append({"placed": pc.placed, "resting": pc.resting})
	return snap


func push_history() -> void:
	history.append(_snapshot())


func clear_hint() -> void:
	hint_cells.clear()
	hint_piece = -1


func after_move() -> void:
	clear_hint()
	finishable = null
	move_token += 1
	refresh()
	if analysis.win and not won:
		won = true
		selected = -1
		cheat.clear()  # the answer has been played
		cheat_holes.clear()
		won_clock = life.clock  # the fish swim home and the coral blooms; the banner follows
		var save := _load_save()
		save.set_value("game", "best", maxi(level + 1, int(save.get_value("game", "best", 1))))
		save.save(SAVE_PATH)
		update_buttons()
	update_status()


func undo() -> void:
	if history.is_empty() or won:
		return
	var snap: Array = history.pop_back()
	for idx in pieces.size():
		pieces[idx].placed = snap[idx].placed
		pieces[idx].resting = snap[idx].resting
	selected = -1
	after_move()


func reset() -> void:
	if won or not has_placed():
		return
	push_history()
	for pc in pieces:
		pc.placed = null
		pc.resting = null
	selected = -1
	after_move()


func take_back(idx: int) -> void:
	if idx < 0 or idx >= pieces.size() or won:
		return
	if pieces[idx].placed == null and pieces[idx].resting == null:
		return
	push_history()
	pieces[idx].placed = null
	pieces[idx].resting = null
	after_move()


## A tap on the tray's dock: Rotate or Flip the selected piece.
func dock_tap(action: String) -> void:
	if won:
		return
	if selected < 0 or selected >= pieces.size():
		set_status("Tap a piece first, then Rotate or Flip.")
		return
	turn(selected, ReefSolver.rotate_cw if action == "turn" else ReefSolver.flip_h)


## A finger held still on a piece flips it: in the tray, in place on the reef,
## or in hand during a drag, so one thumb is enough.
func _flip_held() -> void:
	var pc: Piece = pieces[drag.idx]
	var d := pc.dims()
	drag.grab = Vector2i(d.x - 1 - drag.grab.x, drag.grab.y)
	pc.cells = ReefSolver.flip_h(pc.cells)
	board.queue_redraw()


## Rotate or flip a piece: freely in the tray, in place on the reef if it fits.
func turn(idx: int, fn: Callable) -> void:
	if idx < 0 or idx >= pieces.size() or won:
		return
	if drag != null and drag.moved:
		return  # the drag keys handle the piece in hand
	var pc: Piece = pieces[idx]
	var next: Array[Vector2i] = fn.call(pc.cells)
	if pc.placed == null:
		pc.cells = next
		refresh()
		return
	var d := pc.dims()
	var nd := ReefSolver.dims(next)
	var spots := [
		pc.placed,
		Vector2i(pc.placed.x - (nd.x - d.x) / 2, pc.placed.y - (nd.y - d.y) / 2),
		Vector2i(pc.placed.x - (nd.x - d.x), pc.placed.y - (nd.y - d.y)),
	]
	for s in spots:
		if can_place(idx, next, s.x, s.y):
			push_history()
			pc.cells = next
			pc.placed = s
			after_move()
			return
	set_status("That piece does not fit turned. Move it first.", true)


func step_fish(delta: int) -> void:
	if deal.is_empty():
		return
	fish_override = clampi(current_fish() + delta, ReefDeals.FISH_MIN, ReefDeals.FISH_MAX)
	load_level(level, true)


func current_fish() -> int:
	return ReefDeals.current_fish(level, fish_override)


# ---- solver ----
func _state() -> Array:
	var state: Array = []
	for idx in pieces.size():
		var pc: Piece = pieces[idx]
		if pc.placed == null:
			continue
		var cells: Array[Vector2i] = []
		for c in pc.cells:
			cells.append(Vector2i(pc.placed.x + c.x, pc.placed.y + c.y))
		state.append({"piece": idx, "cells": cells})
	return state


func submit_solve(want_hint := false, kind := "hint") -> void:
	if reef == null or won or deal.is_empty():
		return
	var r := reef
	var names: Array = deal.pieces
	var state := _state()
	var my_move := move_token
	var my_token := token
	var box := {}
	var job := func() -> void:
		box.result = ReefSolver.search(r, names, {"first": true, "state": state, "budget_ms": SOLVE_BUDGET_MS, "big": big_count()})
	var id := WorkerThreadPool.add_task(job)
	if id < 0:
		return
	task = id
	task_box = box
	task_kind = kind
	task_move = my_move
	task_token = my_token
	if want_hint:
		set_status("Thinking of a good move…")


## A first solution from the current position, with this reef's fish.
func solve_first(state := []) -> Dictionary:
	return ReefSolver.search(reef, deal.pieces, {"first": true, "state": state, "budget_ms": SOLVE_BUDGET_MS, "big": big_count()})


## Same as submit_solve but on the calling thread; used by tests.
func solve_now(want_hint := false, kind := "hint") -> void:
	if reef == null or won or deal.is_empty():
		return
	var res := ReefSolver.search(reef, deal.pieces, {"first": true, "state": _state(), "budget_ms": SOLVE_BUDGET_MS, "big": big_count()})
	_on_solved(res, kind, move_token)


func _on_solved(res, kind: String, move: int) -> void:
	if move != move_token or won:
		return
	if kind == "cheat":
		_on_cheat_solved(res)
		return
	finishable = null if res.stopped and res.solution.is_empty() else res.solution.size() > 0
	if res.solution.is_empty():
		if res.stopped:
			set_status("Still looking. Try again in a moment.")
		else:
			set_status("No way to finish from here. Take a piece off the reef and try again.", true)
		return
	var mv: Dictionary = res.solution[0]
	if mv.has("fish"):
		for c in mv.fish_cells:
			hint_cells[c] = true
		set_status("Leave those two glowing squares open for the big fish." if mv.big else "Leave that glowing square open: a fish will move in.")
	else:
		var idx := int(mv.piece)
		for c in mv.cells:
			hint_cells[c] = true
		hint_piece = idx
		set_status("That piece is in the right place. Build around it." if pieces[idx].placed != null else "Try the glowing piece.")
	refresh()


## Cheat shows the whole answer from the current position: an outline where
## every piece goes and the holes the fish will take, so a player who is lost
## can see what finishing looks like and copy it. Pieces already in a place
## that belongs to a finish keep theirs. It stays until Cheat is pressed again,
## the reef changes or the reef is finished.
func cheat_tapped() -> void:
	if won or deal.is_empty():
		return
	if not cheat.is_empty():
		cheat.clear()
		cheat_holes.clear()
		refresh()
		update_status()
		return
	clear_hint()
	refresh()
	set_status("Working out an answer…")
	submit_solve(false, "cheat")


func _on_cheat_solved(res) -> void:
	if won:
		return
	if res.solution.is_empty():
		if res.stopped:
			set_status("Still working. Try Cheat again in a moment.")
		else:
			set_status("Nothing finishes from here. Drag the pieces off the reef, then Cheat again.", true)
		return
	cheat = res.solution
	cheat_holes.clear()
	for mv in cheat:
		if mv.has("fish"):
			for c in mv.fish_cells:
				cheat_holes[c] = true
	refresh()
	set_status("Put each piece on its outline. The fish take the holes that are left: a clownfish one square, the blue tang two.")


## True when piece idx sits exactly where an answer's move puts it.
func piece_on_answer(idx: int, cells: Array) -> bool:
	var pc = pieces[idx]
	if pc.placed == null:
		return false
	var lo := Vector2i(9999, 9999)
	for c in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
	if pc.placed != lo:
		return false
	var want: Array = []
	for c in cells:
		want.append(c - lo)
	return ReefSolver._key(want) == ReefSolver._key(pc.cells)


func hint() -> void:
	if won or deal.is_empty():
		return
	clear_hint()
	refresh()
	submit_solve(true)


# ---- pointer input ----
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(event.position)
			else:
				_release(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and not won and drag == null and reef != null:
			if board.get_global_rect().grow(board.cell * 0.6).has_point(event.position):
				var idx := board_piece_at(_to_local(board, event.position))
				if idx >= 0:
					take_back(idx)
	elif event is InputEventMouseMotion:
		if drag != null:
			_move(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(event)


## The piece under a board-local point. On the reef the square decides; on
## water or just outside the board the nearest piece within EDGE_GRAB of a
## cell counts, so a piece on the border is easy to catch.
func board_piece_at(local: Vector2) -> int:
	for idx in pieces.size():  # a waiting (red) piece lies on top of the others
		var w: Piece = pieces[idx]
		if w.placed != null or w.resting == null:
			continue
		for c in w.cells:
			var corner := Vector2(w.resting.x + c.x, w.resting.y + c.y) * board.cell
			if Rect2(corner, Vector2.ONE * board.cell).has_point(local):
				return idx
	var i := reef.at(int(floor(local.x / board.cell)), int(floor(local.y / board.cell)))
	if i >= 0:
		return occ_index()[i]
	var best := -1
	var best_d := board.cell * EDGE_GRAB
	for idx in pieces.size():
		var pc: Piece = pieces[idx]
		if pc.placed == null and pc.resting == null:
			continue
		var corner: Vector2i = pc.placed if pc.placed != null else pc.resting
		for c in pc.cells:
			var r := Rect2(Vector2(corner.x + c.x, corner.y + c.y) * board.cell, Vector2.ONE * board.cell)
			var dx := maxf(maxf(r.position.x - local.x, local.x - r.end.x), 0.0)
			var dy := maxf(maxf(r.position.y - local.y, local.y - r.end.y), 0.0)
			var d := sqrt(dx * dx + dy * dy)
			if d < best_d:
				best_d = d
				best = idx
	return best


## Viewport point to a Control's local coordinates (CanvasItem has no to_local).
func _to_local(ctrl: Control, pos: Vector2) -> Vector2:
	return ctrl.get_global_transform().affine_inverse() * pos


func _press(pos: Vector2) -> void:
	if won or drag != null or reef == null:
		return
	var idx := -1
	var grab := Vector2i.ZERO
	var unit := 0.0
	var on_board := board.get_global_rect().grow(board.cell * 0.6).has_point(pos)
	var cell_tap := -1
	var origin = null
	var origin_resting = null
	if tray.get_global_rect().has_point(pos) and tray.dock_at(_to_local(tray, pos)) != "":
		drag = {"idx": -1, "dock": tray.dock_at(_to_local(tray, pos)), "moved": false}
		return
	if tray.get_global_rect().has_point(pos):
		var local := _to_local(tray, pos)
		idx = tray.piece_at(local)
		unit = tray.unit
		if idx >= 0:
			grab = _grab(pieces[idx], local - tray.piece_origin(idx), unit)
			origin = null
	elif on_board:
		var local := _to_local(board, pos)
		idx = board_piece_at(local)
		unit = board.cell
		cell_tap = reef.at(int(floor(local.x / board.cell)), int(floor(local.y / board.cell)))
		if idx >= 0:
			origin = pieces[idx].placed
			origin_resting = pieces[idx].resting
			var corner: Vector2i = origin if origin != null else origin_resting
			grab = _grab(pieces[idx], local - Vector2(corner.x, corner.y) * board.cell, unit)
	var now := Time.get_ticks_msec()
	drag = {
		"idx": idx, "start": pos, "grab": grab, "origin": origin, "moved": false,
		"valid": false, "x0": 0, "y0": 0, "cell_tap": cell_tap,
		"pressed_ms": now, "last_ms": now, "long": false, "origin_resting": origin_resting,
	}


func _grab(pc: Piece, rel: Vector2, unit: float) -> Vector2i:
	var d := pc.dims()
	return Vector2i(clampi(int(floor(rel.x / unit)), 0, d.x - 1), clampi(int(floor(rel.y / unit)), 0, d.y - 1))


func _move(pos: Vector2) -> void:
	if drag == null:
		return
	drag.last_ms = Time.get_ticks_msec()  # moving postpones a hold
	if drag.idx < 0:
		return
	if not drag.moved:
		if (pos - drag.start).length() < DRAG_SLOP:
			return
		begin_drag()
	_update_ghost(pos)


func begin_drag() -> void:
	push_history()
	pieces[drag.idx].placed = null
	selected = -1
	drag.moved = true
	clear_hint()
	refresh()


func _update_ghost(pos: Vector2) -> void:
	var local := _to_local(board, pos)
	drag.x0 = roundi((local.x - (drag.grab.x + 0.5) * board.cell) / board.cell)
	drag.y0 = roundi((local.y - (drag.grab.y + 0.5) * board.cell) / board.cell)
	var near := local.x > -board.cell and local.y > -board.cell and local.x < board.size.x + board.cell and local.y < board.size.y + board.cell
	drag.near = near
	drag.valid = near and can_place(drag.idx, pieces[drag.idx].cells, drag.x0, drag.y0)
	board.queue_redraw()


func _release(pos: Vector2) -> void:
	if drag == null:
		return
	var d: Dictionary = drag
	if d.moved:
		_update_ghost(pos)  # finish the ghost at the release point
		drag = null
		var pc: Piece = pieces[d.idx]
		if d.valid:
			pc.placed = Vector2i(d.x0, d.y0)
			pc.resting = null
			selected = -1
		elif d.near:
			pc.placed = null  # a bad spot over the reef: wait there in red until it fits
			pc.resting = clamp_rest(pc, Vector2i(d.x0, d.y0))
			selected = d.idx
		else:
			pc.placed = null  # dropped off the reef: back to the tray
			pc.resting = null
			selected = d.idx
		board.queue_redraw()
		after_move()
		return
	drag = null
	board.queue_redraw()
	if d.has("dock"):
		dock_tap(d.dock)
		return
	if d.get("long", false):
		selected = d.idx  # a long press: flip it as the finger lifts
		clear_hint()
		turn(d.idx, ReefSolver.flip_h)
		update_status()
		return
	if d.idx >= 0:
		var now := Time.get_ticks_msec()
		var again: bool = last_tap_piece == d.idx and now - last_tap_ms < 350
		selected = d.idx
		last_tap_piece = d.idx
		last_tap_ms = now
		clear_hint()
		refresh()
		if again:
			turn(d.idx, ReefSolver.rotate_cw)  # a second quick tap turns the piece
		update_status()
	elif d.cell_tap >= 0:
		_tap_cell(d.cell_tap)


## Tap a reef square: pick the piece on it, or move the selected piece so its
## middle lands there, whether it is in the tray, waiting in red, or already on
## the reef. A spot that does not fit leaves it waiting there in red.
func _tap_cell(i: int) -> void:
	var occ := occ_index()
	if occ[i] >= 0:
		selected = occ[i]
		clear_hint()
		refresh()
		update_status()
		return
	var pc: Piece = pieces[selected] if selected >= 0 else null
	if pc == null:
		selected = -1
	else:
		var p := reef.cells[i]
		var d := pc.dims()
		var s := Vector2i(p.x - (d.x - 1) / 2, p.y - (d.y - 1) / 2)
		push_history()
		pc.placed = null
		if can_place(selected, pc.cells, s.x, s.y):
			pc.placed = s  # its middle on the tapped square
			pc.resting = null
			selected = -1
		else:
			pc.resting = clamp_rest(pc, s)  # it waits there in red, one tap away from a better spot
	clear_hint()
	after_move()


func _key(event: InputEventKey) -> void:
	var in_hand: bool = drag != null and drag.moved and drag.idx >= 0
	var idx: int = drag.idx if in_hand else selected
	if idx < 0 or idx >= pieces.size():
		if event.keycode == KEY_ESCAPE:
			selected = -1
			clear_hint()
			refresh()
			update_status()
		return
	var pc: Piece = pieces[idx]
	match event.keycode:
		KEY_R, KEY_F:
			var cw := event.keycode == KEY_R
			if in_hand:
				var d := pc.dims()
				var old_y: int = drag.grab.y
				if cw:
					drag.grab = Vector2i(d.y - 1 - old_y, drag.grab.x)
				else:
					drag.grab = Vector2i(d.x - 1 - drag.grab.x, drag.grab.y)
				pc.cells = ReefSolver.rotate_cw(pc.cells) if cw else ReefSolver.flip_h(pc.cells)
				board.queue_redraw()
			else:
				turn(idx, ReefSolver.rotate_cw if cw else ReefSolver.flip_h)
		KEY_ESCAPE:
			if in_hand:
				pc.placed = drag.origin
				pc.resting = drag.origin_resting
				history.pop_back()
				drag = null
				refresh()
				update_status()
			else:
				selected = -1
				clear_hint()
				refresh()
				update_status()
		KEY_Z:
			if event.ctrl_pressed or event.meta_pressed:
				undo()
		KEY_BACKSPACE, KEY_DELETE:
			take_back(idx)


# ---- dealing ----
func load_level(n: int, keep_fish := false) -> void:
	level = clampi(n, 1, 999999)
	if not keep_fish:
		fish_override = 0
	var fish := current_fish()
	token += 1
	move_token += 1
	history.clear()
	cheat.clear()
	cheat_holes.clear()
	selected = -1
	won = false
	finishable = null
	shared = false
	clear_hint()
	drag = null
	last_tap_piece = -1
	won_clock = -1.0
	board.growth.clear()
	banner.visible = false
	banner_row.visible = false
	deal = deals.get_deal(level, fish)
	level_label.text = "Reef %d" % level
	if deal.is_empty():
		reef = null
		pieces.clear()
		meta_label.text = "no deal"
		refresh()
		update_status()
		return
	reef = ReefSolver.Reef.new(deal.rows)
	pieces.clear()
	for i in deal.pieces.size():
		var pc := Piece.new()
		pc.name = deal.pieces[i]
		pc.cells.assign(ReefSolver.SHAPES[pc.name])
		pc.color = Color(COLORS[i % COLORS.size()])
		pieces.append(pc)
	fit_board()
	board.growth.clear()
	life.deal(fish, big_count())
	var ways := "%d" % absi(deal.ways) + ("+" if deal.ways < 0 else "")
	meta_label.text = "%s · %s ways" % [deal.label, ways]  # short: the caption's box is pinned to its longest text, and Cheat needs the room
	var save := _load_save()
	save.set_value("game", "level", level)
	save.save(SAVE_PATH)
	refresh()
	after_move()


func _load_save() -> ConfigFile:
	var save := ConfigFile.new()
	save.load(SAVE_PATH)
	return save
