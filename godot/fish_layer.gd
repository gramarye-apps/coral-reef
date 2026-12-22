class_name FishLayer
extends Control
## Fish on their way between the strip and a hole, and the bubbles the settled
## ones blow. Drawn above the board and the tray, in canvas coordinates.

var game: Control


func setup(g: Control) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if game == null or game.life == null:
		return
	var inv := get_global_transform().affine_inverse()
	for f in game.life.fishes:
		if f.where != ReefFish.Where.TRAVELLING:
			continue
		var u := clampf(f.t, 0.0, 1.0)
		var size: float = lerpf(game.life.strip_size(f), game.life.board_size(f), u * u * (3.0 - 2.0 * u))  # grows into its hole on the way
		CoralDraw.fish_ex(self, inv * f.pos, size, 1.0, f.facing, f.lean, f.wag, f.eye, f.speed, 1.0, 1 if f.big else 0)
	for b in game.life.bubbles:
		var p: Vector2 = inv * (b.pos as Vector2)
		var fade: float = 1.0 - float(b.age) / float(b.life)
		draw_circle(p, float(b.r), Color(0.8, 0.95, 1.0, 0.12 * fade))
		draw_arc(p, float(b.r), 0.0, TAU, 12, Color(0.9, 0.98, 1.0, 0.5 * fade), 1.0, true)
