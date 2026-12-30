extends Node2D
## Rejoue un journal d'événements : personnages et horloge.

const MapScript := preload("res://scripts/map/grid_map.gd")
const LOG_PATH := "res://data/events_example.jsonl"
const SPEEDS: Array[float] = [1.0, 5.0, 20.0] ## minutes de jeu par seconde réelle
const SPEED_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3]
const TOKEN_COLORS: Array[Color] = [Color("d9534f"), Color("8e5bd1"), Color("f08c2e"),
		Color("23b5b5"), Color("e66aa8"), Color("ffffff")]
const TOKEN_RADIUS := 6.0
const TOKEN_SPACING := 7.0 ## décalage pour distinguer les personnages superposés
const NAME_SIZE := 24
const NAME_SCALE := 0.4
const MINUTES_PER_DAY := 1440

var _map := MapScript.new()
var _people: Dictionary = {} ## id -> {name, start, moves}
var _time := 0.0
var _end := 0.0
var _start_minute := 0
var _speed := SPEEDS[0]
var _paused := false
var _clock := Label.new()


func _ready() -> void:
	if not _map.load_map():
		push_error("\n".join(_map.errors))
		return
	_load_log()
	var layer := CanvasLayer.new()
	add_child(layer)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	_clock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_clock.add_theme_color_override("font_outline_color", Color.BLACK)
	_clock.add_theme_constant_override("outline_size", 6)
	layer.add_child(_clock)


## Lit le journal. Les lignes invalides sont signalées, les types inconnus ignorés.
func _load_log() -> void:
	var lines := FileAccess.get_file_as_string(LOG_PATH).split("\n")
	for i in lines.size():
		if lines[i].strip_edges().is_empty():
			continue
		var event: Variant = JSON.parse_string(lines[i])
		if not event is Dictionary:
			push_warning("Journal, ligne %d illisible" % (i + 1))
			continue
		match event.get("type", ""):
			"start":
				var parts: PackedStringArray = str(event.get("start_time", "00:00")).split(":")
				_start_minute = int(parts[0]) * 60 + int(parts[1])
			"spawn":
				if _map.locations.has(event.get("location", "")):
					_people[event["who"]] = {"name": event["name"], "start": event["location"], "moves": []}
				else:
					push_warning("Journal, ligne %d : lieu inconnu" % (i + 1))
			"move":
				if _people.has(event.get("who", "")) and _map.locations.has(event.get("to", "")):
					_people[event["who"]]["moves"].append(event)
					_end = maxf(_end, float(event["arrive"]))
				else:
					push_warning("Journal, ligne %d : personnage ou lieu inconnu" % (i + 1))


## Position d'un personnage à l'instant donné, calculée sans état (rejouable).
func position_of(id: String, time: float) -> Vector2:
	var person: Dictionary = _people[id]
	var location: String = person["start"]
	for move: Dictionary in person["moves"]:
		if time < float(move["t"]):
			break
		if time < float(move["arrive"]):
			var path := _map.get_path_cells(location, move["to"])
			var progress := inverse_lerp(float(move["t"]), float(move["arrive"]), time)
			var step := progress * (path.size() - 1)
			var index := mini(floori(step), path.size() - 2)
			if index < 0:
				break
			return _map.cell_to_world(path[index]).lerp(_map.cell_to_world(path[index + 1]), step - index)
		location = move["to"]
	return _map.cell_to_world(_map.get_entrance(location))


func _process(delta: float) -> void:
	if not _paused:
		_time = minf(_time + delta * _speed, _end)
	var minute := _start_minute + floori(_time)
	_clock.text = "Jour %d  %02d:%02d  ×%d%s\nEspace : pause · 1, 2, 3 : vitesse · R : recommencer" % [
			floori(float(minute) / MINUTES_PER_DAY) + 1, floori(minute / 60.0) % 24, minute % 60,
			int(_speed), "  (pause)" if _paused else ""]
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_SPACE:
		_paused = not _paused
	elif event.physical_keycode == KEY_R:
		_time = 0.0
	elif SPEED_KEYS.has(event.physical_keycode):
		_speed = SPEEDS[SPEED_KEYS.find(event.physical_keycode)]


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var index := 0
	for id: String in _people:
		var side := index - (_people.size() - 1) / 2.0
		var pos := position_of(id, _time) + Vector2(side * TOKEN_SPACING, 0)
		var color := TOKEN_COLORS[index % TOKEN_COLORS.size()]
		draw_circle(pos, TOKEN_RADIUS + 1.0, Color.BLACK)
		draw_circle(pos, TOKEN_RADIUS, color)
		var label_pos := pos + Vector2(0, TOKEN_RADIUS + 8.0 + (index % 2) * 7.0)
		draw_set_transform(label_pos, 0.0, Vector2.ONE * NAME_SCALE)
		var width := font.get_string_size(_people[id]["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
		var origin := Vector2(-width / 2.0, 0)
		draw_string_outline(font, origin, _people[id]["name"], HORIZONTAL_ALIGNMENT_LEFT, -1,
				NAME_SIZE, 8, Color.BLACK)
		draw_string(font, origin, _people[id]["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, color)
		draw_set_transform(Vector2.ZERO)
		index += 1
