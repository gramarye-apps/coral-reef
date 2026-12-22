class_name ReefDeals
extends RefCounted
## The precomputed deal pack written by tools/make-deals.mjs: every reef
## number and fish count maps to one fixed reef, pieces and a difficulty label.

const FISH_MIN := 3  # one fish is the calendar puzzle; two is too quiet to start
const FISH_MAX := 8

var data := {}


func _init(path := "res://deals.json") -> void:
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text) if not text.is_empty() else null
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("deal pack unreadable: " + path)
		return
	data = parsed


## Few fish first, but never fewer than three: with one fish this is the
## wooden calendar puzzle again, and with more fish there is more to hold in
## the head at once.
static func fish_for_level(level: int) -> int:
	if level <= 3:
		return 3
	if level <= 6:
		return 4
	if level <= 10:
		return 5
	if level <= 15:
		return 6
	if level <= 21:
		return 7
	return 8


## Blue tangs per reef by fish count: one at two to four fish, two at five to
## six, three from seven, so the number of separate single holes stays small.
static func big_for(fish: int) -> int:
	if fish < 2:
		return 0
	if fish >= 7:
		return 3
	if fish >= 5:
		return 2
	return 1


static func current_fish(level: int, override: int) -> int:
	return override if override > 0 else fish_for_level(level)


## Reef numbers wrap around the pack, so any number has a deal.
func get_deal(level: int, fish: int) -> Dictionary:
	var pack_levels := maxi(1, int(data.get("levels", 1)))
	var key := "%d:%d" % [(level - 1) % pack_levels + 1, fish]
	if not data.has("deals") or not data.deals.has(key):
		return {}
	var d: Array = data.deals[key]
	var names := String(d[1])
	var pieces: Array = []
	for i in names.length():
		pieces.append(names[i])
	return {
		"level": level,
		"fish": fish,
		"big": big_for(fish),
		"rows": Array(String(d[0]).split("/")),
		"pieces": pieces,
		"label": String(d[2]),
		"ways": int(d[3]),
	}
