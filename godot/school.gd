class_name SchoolView
extends Control
## The stretch of water where the fish without a home search for one. Fish
## that found a hole are on the board, not here, so the bright fish left can
## be counted at a glance.

var game: Control


func setup(g: Control) -> void:
	game = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if game == null or game.reef == null or game.life == null:
		return
	var inv := get_global_transform().affine_inverse()
	for f in game.life.fishes:
		if f.where != ReefFish.Where.SCHOOL:
			continue
		var s := minf(game.life.strip_size(f), size.y - 10.0)
		CoralDraw.fish_ex(self, inv * f.pos, s, 1.0, f.facing, f.lean, f.wag, f.eye, f.speed, 1.0, 1 if f.big else 0)
