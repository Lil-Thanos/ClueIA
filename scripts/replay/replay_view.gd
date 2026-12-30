extends Node2D
## Rejoue un journal d'événements : personnages et horloge.

const MapScript := preload("res://scripts/map/grid_map.gd")
const LOG_PATH := "res://data/events_example.jsonl"
const SPEEDS: Array[float] = [1.0, 5.0, 20.0] ## minutes de jeu par seconde réelle
const SPEED_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3]
const TOKEN_COLORS: Array[Color] = [Color("d9534f"), Color("8e5bd1"), Color("f08c2e"),
		Color("23b5b5"), Color("e66aa8"), Color("ffffff")]
const MINUTES_PER_DAY := 1440

var _map := MapScript.new()
var _people: Dictionary = {} ## id -> {name, start, moves}
var _time := 0.0
var _end := 0.0
var _start_minute := 0
var _speed := SPEEDS[0]
var _paused := false
var _clock := Label.new()
var _weather: Array = [] ## événements météo, dans l'ordre du journal
var _forced_weather := -1
var _story: Array = [] ## crime, découverte et paroles
var _journal := Label.new()

const WEATHERS: Array[String] = ["clear", "cloudy", "rain", "fog"]
const WEATHER_NAMES: Array[String] = ["Dégagé", "Nuageux", "Pluie", "Brouillard"]


func _ready() -> void:
	if not _map.load_map():
		push_error("\n".join(_map.errors))
		return
	_load_log()
	_end = maxf(_end, float(MINUTES_PER_DAY))
	var layer := CanvasLayer.new()
	layer.layer = 2 # au-dessus de la pluie et du brouillard
	add_child(layer)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	_clock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_clock.add_theme_color_override("font_outline_color", Color.BLACK)
	_clock.add_theme_constant_override("outline_size", 6)
	layer.add_child(_clock)
	_journal.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 8)
	_journal.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_journal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_journal.add_theme_font_size_override("font_size", 13)
	_journal.add_theme_color_override("font_outline_color", Color.BLACK)
	_journal.add_theme_constant_override("outline_size", 6)
	layer.add_child(_journal)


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
			"weather":
				if WEATHERS.has(event.get("kind", "")):
					_weather.append(event)
			"crime", "discover", "say":
				_story.append(event)
				_end = maxf(_end, float(event["t"]) + 60.0)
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
	_update_journal()
	_clock.text = "Jour %d  %02d:%02d  ×%d  %s%s\nEspace : pause · 1, 2, 3 : vitesse · H : +1 h · M : météo · N : fait suivant · J : journal · R : recommencer" % [
			floori(float(minute) / MINUTES_PER_DAY) + 1, floori(minute / 60.0) % 24, minute % 60,
			int(_speed), WEATHER_NAMES[WEATHERS.find(weather())], "  (pause)" if _paused else ""]


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_SPACE:
		_paused = not _paused
	elif event.physical_keycode == KEY_R:
		_time = 0.0
	elif event.physical_keycode == KEY_H:
		_time = minf(_time + 60.0, _end)
	elif event.keycode == KEY_M:
		# -1 = météo du journal, puis chaque météo forcée pour les essais.
		_forced_weather = -1 if _forced_weather == WEATHERS.size() - 1 else _forced_weather + 1
	elif event.keycode == KEY_J:
		_journal.visible = not _journal.visible
	elif event.keycode == KEY_N:
		for entry: Dictionary in _story:
			if float(entry["t"]) > _time:
				_time = float(entry["t"])
				break
	elif SPEED_KEYS.has(event.physical_keycode):
		_speed = SPEEDS[SPEED_KEYS.find(event.physical_keycode)]


func weather() -> String:
	if _forced_weather >= 0:
		return WEATHERS[_forced_weather]
	var kind := "clear"
	for event: Dictionary in _weather:
		if float(event["t"]) <= _time:
			kind = event["kind"]
	return kind


func hour() -> float:
	return fmod((_start_minute + _time) / 60.0, 24.0)


## Bâtiment où se trouve le personnage, ou "" s'il est dehors ou en chemin.
func inside_of(id: String, time: float) -> String:
	if is_gone(id):
		return ""
	var location: String = _people[id]["start"]
	for move: Dictionary in _people[id]["moves"]:
		if time < float(move["t"]):
			break
		if time < float(move["arrive"]):
			return ""
		location = move["to"]
	return location if _map.locations[location]["indoor"] else ""


## Les quatre derniers faits connus. Le crime lui-même n'est pas annoncé.
func _update_journal() -> void:
	var lines: PackedStringArray = []
	for entry: Dictionary in _story:
		if float(entry["t"]) > _time or entry["type"] == "crime":
			continue
		var who: String = _people[entry["who"]]["name"] + " : " if entry.has("who") else ""
		lines.append(who + str(entry["text"]))
	_journal.text = "\n".join(lines.slice(maxi(0, lines.size() - 4)))


## Vrai si ce personnage est la victime et que le crime a eu lieu.
func is_gone(id: String) -> bool:
	for entry: Dictionary in _story:
		if entry["type"] == "crime" and entry["victim"] == id:
			return _time >= float(entry["t"])
	return false


## Lieu placé sous scellés, ou "" avant la découverte.
func sealed_place() -> String:
	for entry: Dictionary in _story:
		if entry["type"] == "discover" and _time >= float(entry["t"]):
			return entry["location"]
	return ""
