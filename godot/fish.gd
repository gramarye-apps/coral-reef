class_name ReefFish
extends RefCounted
## One clownfish and its mood. It searches the strip for a home, swims to a
## hole once one is sealed for it, and hovers there once it has arrived.
## Positions are in canvas (global) coordinates.

enum Where { SCHOOL, TRAVELLING, HOME }
enum Mood { CRUISE, HOVER, DART, PEEK }

const NO_HOLE := Vector2i(-99, -99)

var where: int = Where.SCHOOL
var target_where: int = Where.HOME  # where a journey ends
var mood: int = Mood.CRUISE
var pos := Vector2.ZERO
var facing := 1.0  # 1 faces right, -1 faces left
var speed := 0.4  # 0 still .. 1 darting; drives tail and body
var wag := 0.0  # tail phase
var eye := Vector2.ZERO  # pupil offset, -1..1 each way
var look := Vector2.ZERO  # pupil offset wanted
var lean := 0.0  # body tilt in radians
var scale := 1.0
const BOB := 1.0  # how far a searching fish drifts up and down in its row

var lane := Vector2.ZERO  # left and right x it searches between
var base_y := 0.0
var row := 0  # the row of the strip it swims in: 0 the upper one (tangs), 1 the lower one
var timer := 0.0  # time left in the current mood
var seed := 0.0
var clock := 0.0
var holes: Array = []  # the squares of its home, once it has one (two for a big fish)
var big := false  # needs two touching squares
var from := Vector2.ZERO
var to := Vector2.ZERO
var ctrl := Vector2.ZERO
var t := 0.0
var dur := 0.75
var delay := 0.0
var settle := 0.0  # bounce left after arriving


func _init(p_seed := 0.0) -> void:
	seed = p_seed
	wag = p_seed * TAU
	timer = 0.3 + p_seed


## Search the lane: cruise, hover and glance around, dart, or peek up at the reef.
func update_school(delta: float) -> void:
	clock += delta
	timer -= delta
	if timer <= 0.0:
		_pick_mood()
	match mood:
		Mood.HOVER:
			speed = move_toward(speed, 0.12, delta * 3.0)
			lean = move_toward(lean, 0.0, delta * 2.0)
			if randf() < delta * 5.0:
				look = Vector2(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6))
		Mood.PEEK:
			speed = move_toward(speed, 0.15, delta * 3.0)
			look = Vector2(0.0, -1.0)
			lean = move_toward(lean, -0.18 * facing, delta * 3.0)  # a gentle look up: a steeper one swings the tail into the row below
		Mood.DART:
			speed = 1.0
			look = Vector2(1.0, 0.0)
		_:
			speed = move_toward(speed, 0.45, delta * 2.0)
			lean = move_toward(lean, 0.0, delta * 2.0)
			look = Vector2(1.0, 0.0)
	pos.x += facing * (16.0 + 120.0 * speed) * delta
	pos.y = base_y + sin(clock * 1.7 + seed * 6.0) * BOB
	if pos.x < lane.x:
		pos.x = lane.x
		facing = 1.0
		_rest()
	elif pos.x > lane.y:
		pos.x = lane.y
		facing = -1.0
		_rest()
	wag += delta * (3.0 + 14.0 * speed)
	eye = eye.lerp(look, minf(1.0, delta * 10.0))


func _rest() -> void:
	mood = Mood.HOVER
	timer = randf_range(0.3, 0.8)
	speed = 0.1


func _pick_mood() -> void:
	var r := randf()
	if r < 0.18:
		mood = Mood.HOVER
		timer = randf_range(0.4, 0.9)
	elif r < 0.32:
		mood = Mood.PEEK
		timer = randf_range(0.6, 1.2)
	elif r < 0.42:
		mood = Mood.DART
		timer = randf_range(0.2, 0.32)
	else:
		mood = Mood.CRUISE
		timer = randf_range(0.8, 2.0)


## Swim to a point along a curved path.
func go_to(target: Vector2, p_dur := 0.75, lift := 70.0) -> void:
	from = pos
	to = target
	t = 0.0
	dur = p_dur
	where = Where.TRAVELLING
	var mid := (from + to) / 2.0
	var d := (to - from).normalized()
	ctrl = mid + Vector2(d.y, -d.x) * lift


func update_travel(delta: float) -> void:
	if delay > 0.0:
		delay -= delta
		wag += delta * 8.0
		return
	t += delta / dur
	var prev := pos
	pos = _bezier(minf(t, 1.0))
	var v := pos - prev
	if absf(v.x) > 0.5:
		facing = signf(v.x)
	speed = 1.0
	lean = clampf(v.y / maxf(1.0, absf(v.x)) * 0.5, -0.45, 0.45) * facing
	look = Vector2.ZERO
	wag += delta * 18.0
	if t >= 1.0:
		pos = to
		where = target_where
		if where == Where.HOME:
			settle = 0.5
			speed = 0.8
		else:
			timer = 0.6
		lean = 0.0


func _bezier(u: float) -> Vector2:
	var a := from.lerp(ctrl, u)
	var b := ctrl.lerp(to, u)
	return a.lerp(b, u)


func has_home() -> bool:
	return not holes.is_empty()


## Hover in the hole, look around, wag now and then. A big fish in an upright
## pair of squares turns on its side to fit.
func update_home(delta: float, hole_centre: Vector2, upright: bool) -> void:
	clock += delta
	settle = maxf(0.0, settle - delta)
	speed = move_toward(speed, 0.8 if settle > 0.0 else 0.22, delta * 2.0)
	var reach := 1.6 if big else 3.0
	var r := reach + reach * sin(clock * 0.9 + seed * 5.0)
	pos = hole_centre + Vector2(cos(clock * 1.3 + seed * 9.0) * r, sin(clock * 2.1 + seed * 4.0) * r * 0.6)
	if upright:
		lean = move_toward(lean, PI / 2 * -facing, delta * 6.0)  # nose up, whichever way it faces
	else:
		lean = sin(clock * 1.1 + seed) * 0.08
	if randf() < delta * 0.8:
		look = Vector2(randf_range(-1.0, 1.0), randf_range(-0.5, 0.5))
	if randf() < delta * 0.25:
		facing = -facing
		speed = 0.6
	wag += delta * (3.0 + 12.0 * speed)
	eye = eye.lerp(look, minf(1.0, delta * 8.0))
