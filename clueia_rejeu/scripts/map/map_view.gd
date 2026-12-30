extends Node2D
## Dessine la carte, gère la caméra et le calque de debug (F3).

const MapScript := preload("res://scripts/map/grid_map.gd")
const ReplayScript := preload("res://scripts/replay/replay_view.gd")
const COLORS := {
	".": Color("6a9a4f"), "=": Color("8b8d91"), ":": Color("cdbb94"), "f": Color("b8966f"),
	"D": Color("e8c33c"), "#": Color("4a3f3a"), "~": Color("4a80b8"), "T": Color("2f5d34"),
}
const MAX_ZOOM := 6.0
const ZOOM_STEP := 1.15
const PAN_SPEED := 600.0 ## pixels écran par seconde
const FONT_SIZE := 32 ## dessinée puis réduite pour rester nette au zoom
const LABEL_SCALE := 0.4
const DEBUG_GRID_COLOR := Color(0, 0, 0, 0.25)
const PATH_COLOR := Color("e0453a")
const NO_CELL := Vector2i(-1, -1)
const PARK_BORDER_COLOR := Color("d5e8b0")

var _map := MapScript.new()
var _debug := false
var _point_a := NO_CELL
var _point_b := NO_CELL
var _path: Array[Vector2i] = []
var _info := Label.new()

@onready var _camera: Camera2D = $Camera2D


func _ready() -> void:
	if not _map.load_map():
		push_error("\n".join(_map.errors))
		return
	var layer := CanvasLayer.new()
	add_child(layer)
	_info.position = Vector2(12, 8)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 6)
	layer.add_child(_info)
	_camera.position = _map_size() / 2.0
	_camera.zoom = Vector2.ONE * _min_zoom()
	get_viewport().size_changed.connect(_on_viewport_resized)
	add_child(ReplayScript.new())
	_update_info()


func _map_size() -> Vector2:
	return Vector2(_map.WIDTH, _map.HEIGHT) * _map.tile_size


## Zoom minimal : la carte entière tient à l'écran.
func _min_zoom() -> float:
	var ratio := get_viewport_rect().size / _map_size()
	return minf(ratio.x, ratio.y)


func _on_viewport_resized() -> void:
	_set_zoom(_camera.zoom.x)


func _set_zoom(value: float) -> void:
	_camera.zoom = Vector2.ONE * clampf(value, _min_zoom(), maxf(MAX_ZOOM, _min_zoom()))
	_clamp_camera()


func _clamp_camera() -> void:
	var size := _map_size()
	var half := get_viewport_rect().size / _camera.zoom / 2.0
	for axis in 2:
		if half[axis] * 2.0 >= size[axis]:
			_camera.position[axis] = size[axis] / 2.0
		else:
			_camera.position[axis] = clampf(_camera.position[axis], half[axis], size[axis] - half[axis])


func _process(delta: float) -> void:
	# Touches physiques : WASD correspond à ZQSD sur un clavier AZERTY.
	var direction := Vector2(
			float(_pressed(KEY_D, KEY_RIGHT)) - float(_pressed(KEY_A, KEY_LEFT)),
			float(_pressed(KEY_S, KEY_DOWN)) - float(_pressed(KEY_W, KEY_UP)))
	if direction != Vector2.ZERO:
		_camera.position += direction.normalized() * PAN_SPEED * delta / _camera.zoom.x
		_clamp_camera()


func _pressed(letter: Key, arrow: Key) -> bool:
	return Input.is_physical_key_pressed(letter) or Input.is_physical_key_pressed(arrow)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_debug = not _debug
		_point_a = NO_CELL
		_point_b = NO_CELL
		_path.clear()
		_update_info()
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_set_zoom(_camera.zoom.x * ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				_set_zoom(_camera.zoom.x / ZOOM_STEP)
			MOUSE_BUTTON_LEFT:
				if _debug:
					_place_point(_map.world_to_cell(get_global_mouse_position()))
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		_camera.position -= event.relative / _camera.zoom.x
		_clamp_camera()


## Premier clic : A. Deuxième : B et chemin. Troisième : nouveau A.
func _place_point(cell: Vector2i) -> void:
	if not _map.is_walkable(cell):
		return
	if _point_a == NO_CELL or _point_b != NO_CELL:
		_point_a = cell
		_point_b = NO_CELL
		_path.clear()
	else:
		_point_b = cell
		_path = _map.find_path(_point_a, _point_b)
	_update_info()
	queue_redraw()


func _update_info() -> void:
	if not _debug:
		_info.text = "F3 : debug"
	elif _point_a == NO_CELL:
		_info.text = "Debug : cliquez pour poser le point A"
	elif _point_b == NO_CELL:
		_info.text = "Point A %s : cliquez pour poser le point B" % _point_a
	elif _path.is_empty():
		_info.text = "Aucun chemin"
	else:
		_info.text = "Longueur du chemin : %d cases" % (_path.size() - 1)


func _draw() -> void:
	var tile := float(_map.tile_size)
	for y in _map.rows.size():
		for x in _map.rows[y].length():
			var c := _map.rows[y][x]
			draw_rect(Rect2(x * tile, y * tile, tile, tile), COLORS.get(c, Color.MAGENTA))
	if _debug:
		_draw_debug(tile)
	for id: String in _map.locations:
		var rect := _map.get_rect(id)
		var center := (Vector2(rect.position) + Vector2(rect.size) / 2.0) * tile
		var text: String = _map.locations[id]["name"]
		if id == "parc":
			draw_set_transform(Vector2.ZERO)
			draw_rect(Rect2(Vector2(rect.position) * tile, Vector2(rect.size) * tile), PARK_BORDER_COLOR, false, 2.0)
		_draw_label(center, text + ("\n" + id if _debug else ""))
	draw_set_transform(Vector2.ZERO)


func _draw_debug(tile: float) -> void:
	var size := _map_size()
	for x in _map.WIDTH + 1:
		draw_line(Vector2(x * tile, 0), Vector2(x * tile, size.y), DEBUG_GRID_COLOR)
	for y in _map.HEIGHT + 1:
		draw_line(Vector2(0, y * tile), Vector2(size.x, y * tile), DEBUG_GRID_COLOR)
	for id: String in _map.locations:
		draw_circle(_map.cell_to_world(_map.get_entrance(id)), tile * 0.3, Color.WHITE)
	for i in range(1, _path.size()):
		draw_line(_map.cell_to_world(_path[i - 1]), _map.cell_to_world(_path[i]), PATH_COLOR, 3.0)
	for point: Vector2i in [_point_a, _point_b]:
		if point != NO_CELL:
			draw_circle(_map.cell_to_world(point), tile * 0.4, PATH_COLOR)


func _draw_label(center: Vector2, text: String) -> void:
	var font := ThemeDB.fallback_font
	var size := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	draw_set_transform(center, 0.0, Vector2.ONE * LABEL_SCALE)
	var origin := Vector2(-size.x / 2.0, -size.y / 2.0 + font.get_ascent(FONT_SIZE))
	draw_multiline_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_CENTER, size.x,
			FONT_SIZE, -1, 8, Color.BLACK)
	draw_multiline_string(font, origin, text, HORIZONTAL_ALIGNMENT_CENTER, size.x, FONT_SIZE)
