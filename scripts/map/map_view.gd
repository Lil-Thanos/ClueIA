extends Node2D
## Vue isométrique du village. La logique reste sur la grille carrée (GridMap2D).

const MapScript := preload("res://scripts/map/grid_map.gd")
const ReplayScript := preload("res://scripts/replay/replay_view.gd")

const SkyScript := preload("res://scripts/map/sky.gd")
const NIGHT_TINT := Color(0.36, 0.43, 0.7)
const DUSK_TINT := Color(1.0, 0.72, 0.55)
const HW := 16.0 ## demi-largeur d'une case à l'écran
const HH := 8.0 ## demi-hauteur
const WALL_H := 24.0
const ROOF_STEP := 6.0
const ROOF_DEPTH := 3
const HEADROOM := 90.0
const MAX_ZOOM := 5.0
const ZOOM_STEP := 1.15
const PAN_SPEED := 600.0
const LABEL_SIZE := 12
const NO_CELL := Vector2i(-1, -1)
const GROUND := {
	".": Color("79b356"), "=": Color("9a968e"), ":": Color("d9c7a0"), "f": Color("b8966f"),
	"D": Color("b8966f"), "#": Color("8a8070"), "~": Color("3f86bd"), "T": Color("679e49"),
	"s": Color("ecd9a0"), "m": Color("6b7c4a"), "+": Color("79b356"),
}
## [couleur des murs, couleur du toit]
const HOUSE := [Color("e8d8b8"), Color("b5533c")]
const STYLES := {
	"commissariat": [Color("cdd5e0"), Color("3b5998")], "eglise": [Color("ddd6c8"), Color("5d5470")],
	"cafe": [Color("e9c9a0"), Color("8a3b2a")], "epicerie": [Color("e6e2d3"), Color("2f8a5f")],
	"bibliotheque": [Color("c98f6a"), Color("5a2f2f")], "mairie": [Color("efe6c9"), Color("8c7a3a")],
	"clinique": [Color("f4f6f7"), Color("7f9aa8")], "bar": [Color("6b4a6e"), Color("2f2338")],
	"salon_coiffure": [Color("f2c4d3"), Color("a04d72")], "motel": [Color("f0c987"), Color("9a4f2a")],
	"entrepot": [Color("9a9ea3"), Color("5a6068")], "maison_dunes": [Color("cfe3e8"), Color("46707f")],
	"maison_port": [Color("f3e2a9"), Color("6b5b95")], "maison_phare": [Color("f1f1ee"), Color("c0392b")],
}


## Objet en volume, trié en profondeur par sa position verticale.
class Item extends Node2D:
	var painter: Callable

	func _draw() -> void:
		painter.call(self)


var _map := MapScript.new()
var _replay: Node
var _objects := Node2D.new()
var _overlay := Item.new()
var _tokens: Dictionary = {}
var _glow := Item.new()
var _sky := SkyScript.new()
var _lamps: PackedVector2Array = []
var _windows: PackedVector2Array = []
var _animated: Array[Item] = [] ## fumées et bateaux
var _night := 0.0
var _elapsed := 0.0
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
	_objects.y_sort_enabled = true
	add_child(_objects)
	_build_objects()
	_replay = ReplayScript.new()
	add_child(_replay)
	_build_tokens()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.painter = _paint_glow
	_glow.z_index = 5
	add_child(_glow)
	_overlay.painter = _paint_overlay
	_overlay.z_index = 10
	add_child(_overlay)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(_sky)
	_info.position = Vector2(12, 8)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 6)
	layer.add_child(_info)
	RenderingServer.set_default_clear_color(Color("1f3a52"))
	_camera.position = _bounds().get_center()
	_camera.zoom = Vector2.ONE * _min_zoom()
	get_viewport().size_changed.connect(func() -> void: _set_zoom(_camera.zoom.x))
	_update_info()


# --- Projection ---

func _iso(x: float, y: float, height: float = 0.0) -> Vector2:
	return Vector2((x - y) * HW, (x + y) * HH - height)


func _screen_to_cell(pos: Vector2) -> Vector2i:
	var a := pos.x / HW
	var b := pos.y / HH
	return Vector2i(floori((a + b) / 2.0), floori((b - a) / 2.0))


func _diamond(x: float, y: float) -> PackedVector2Array:
	return PackedVector2Array([_iso(x, y), _iso(x + 1, y), _iso(x + 1, y + 1), _iso(x, y + 1)])


func _bounds() -> Rect2:
	var left := -_map.HEIGHT * HW
	return Rect2(left, -HEADROOM, _map.WIDTH * HW - left,
			(_map.WIDTH + _map.HEIGHT) * HH + HEADROOM)


# --- Caméra ---

func _min_zoom() -> float:
	var ratio := get_viewport_rect().size / _bounds().size
	return minf(ratio.x, ratio.y)


func _set_zoom(value: float) -> void:
	_camera.zoom = Vector2.ONE * clampf(value, _min_zoom(), MAX_ZOOM)
	_clamp_camera()


func _clamp_camera() -> void:
	var area := _bounds()
	var half := get_viewport_rect().size / _camera.zoom / 2.0
	for axis in 2:
		if half[axis] * 2.0 >= area.size[axis]:
			_camera.position[axis] = area.get_center()[axis]
		else:
			_camera.position[axis] = clampf(_camera.position[axis],
					area.position[axis] + half[axis], area.end[axis] - half[axis])


func _process(delta: float) -> void:
	var direction := Vector2(
			float(_pressed(KEY_D, KEY_RIGHT)) - float(_pressed(KEY_A, KEY_LEFT)),
			float(_pressed(KEY_S, KEY_DOWN)) - float(_pressed(KEY_W, KEY_UP)))
	if direction != Vector2.ZERO:
		_camera.position += direction.normalized() * PAN_SPEED * delta / _camera.zoom.x
		_clamp_camera()
	var index := 0
	for id: String in _tokens:
		var cell: Vector2 = _replay.position_of(id, _replay._time) / _map.tile_size
		# Petit décalage en cercle pour distinguer les personnages réunis.
		var offset := Vector2.from_angle(index * 2.4) * Vector2(12.0, 6.0)
		_tokens[id].position = _iso(cell.x, cell.y) + offset
		_tokens[id].visible = not _replay.is_gone(id) and _replay.inside_of(id, _replay._time).is_empty()
		index += 1
	_update_ambiance(delta)
	_overlay.queue_redraw()


func _pressed(letter: Key, arrow: Key) -> bool:
	return Input.is_physical_key_pressed(letter) or Input.is_physical_key_pressed(arrow)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_debug = not _debug
		_point_a = NO_CELL
		_point_b = NO_CELL
		_path.clear()
		_update_info()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_camera.zoom.x * ZOOM_STEP)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_camera.zoom.x / ZOOM_STEP)
		elif event.button_index == MOUSE_BUTTON_LEFT and _debug:
			_place_point(_screen_to_cell(get_global_mouse_position()))
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		_camera.position -= event.relative / _camera.zoom.x
		_clamp_camera()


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


func _update_info() -> void:
	if not _debug:
		_info.text = "F3 : debug"
	elif _point_b == NO_CELL:
		_info.text = "Debug : posez le point %s" % ("A" if _point_a == NO_CELL else "B")
	elif _path.is_empty():
		_info.text = "Aucun chemin"
	else:
		_info.text = "Longueur du chemin : %d cases" % (_path.size() - 1)


# --- Sol (dessiné une seule fois) ---

func _draw() -> void:
	for y in _map.rows.size():
		for x in _map.WIDTH:
			var c := _map.rows[y][x]
			var seed_value := (x * 37 + y * 91 + x * y) % 23
			var color: Color = GROUND[c].darkened((seed_value % 4) * 0.015)
			draw_colored_polygon(_diamond(x, y), color)
			var mid := _iso(x + 0.5, y + 0.5)
			if c == "." and seed_value < 2:
				draw_circle(mid, 1.3, Color("fff3a0") if seed_value == 0 else Color("f4a6c0"))
			elif c == "." and seed_value < 6:
				draw_line(mid, mid + Vector2(-2, -3), Color("4f8a3a"), 1.0)
				draw_line(mid, mid + Vector2(2, -3), Color("4f8a3a"), 1.0)
			elif c == ":" and seed_value % 2 == 0:
				draw_line(mid - Vector2(6, 0), mid + Vector2(0, 3), Color("bfae88"), 1.0)
			elif c == "~" and seed_value < 5:
				draw_line(mid - Vector2(5, 0), mid + Vector2(5, 0), Color("a9d4f0"), 1.0)
			elif c == "s" and seed_value < 6:
				draw_circle(mid, 0.8, Color("c9b377"))
			if c == "~" and _map.get_char(Vector2i(x, y - 1)) == "s":
				draw_line(_iso(x, y), _iso(x + 1, y), Color.WHITE, 2.0)


# --- Objets ---

func _add_item(x: float, y: float, painter: Callable) -> void:
	var item := Item.new()
	item.position = _iso(x, y)
	item.painter = painter
	_objects.add_child(item)


func _build_objects() -> void:
	for y in _map.HEIGHT:
		for x in _map.WIDTH:
			var cell := Vector2i(x, y)
			var c := _map.get_char(cell)
			var id := _map.get_location_id_at(cell)
			var mid := Vector2(x + 0.5, y + 0.5)
			if c == "#" or c == "f" or c == "D":
				_add_item(mid.x, mid.y, _paint_block.bind(cell, id))
				_register_windows(cell, id)
			elif c == "T":
				_add_item(mid.x, mid.y, _paint_tree.bind(id == "foret", (x * 5 + y * 3) % 4))
			elif c == "+":
				_add_item(mid.x, mid.y, _paint_grave)
			elif c == "m" and (x * 3 + y * 7) % 5 == 0:
				_add_item(mid.x, mid.y, _paint_reeds)
			elif c == "." and x % 6 == 0 and _map.get_char(cell + Vector2i.DOWN) == "=":
				_add_item(mid.x, mid.y, _paint_lamp)
				_lamps.append(_iso(mid.x, mid.y, 26.0))
			elif c == "." and (x * 5 + y * 11) % 7 == 0 and _near_building(cell):
				_add_item(mid.x, mid.y, _paint_bush.bind((x + y) % 3))
	for id: String in _map.locations:
		if _map.locations[id]["indoor"]:
			var r := _map.get_rect(id)
			_add_item(r.position.x + (r.size.x >> 1), r.position.y + (r.size.y >> 1), _paint_crown.bind(id))
			var crown: Item = _objects.get_child(_objects.get_child_count() - 1)
			crown.z_index = 1
			_animated.append(crown)
	for i in 4:
		_add_item(14.0 + i * 24.0, 53.0 + (i % 2) * 1.5, _paint_boat.bind(i))
		_animated.append(_objects.get_child(_objects.get_child_count() - 1))
	var place := _map.get_rect("place_centrale")
	_add_item(place.position.x + 7.0, place.position.y + 5.0, _paint_fountain)
	for offset: Vector2 in [Vector2(3, 2), Vector2(11, 2), Vector2(3, 8), Vector2(11, 8)]:
		var spot := Vector2(place.position) + offset
		_add_item(spot.x, spot.y, _paint_bench)
	for i in 7:
		_add_item(22.5 + i * 10.0, 47.5 + (i % 2), _paint_parasol.bind(i))


func _roof_height(cx: int, cy: int, r: Rect2i) -> float:
	var edge := mini(mini(cx - r.position.x, r.end.x - cx), mini(cy - r.position.y, r.end.y - cy))
	return WALL_H + mini(edge, ROOF_DEPTH) * ROOF_STEP


## Une tranche de bâtiment par case : murs visibles (sud et est) et morceau de toit.
func _paint_block(n: Node2D, cell: Vector2i, id: String) -> void:
	var r := _map.get_rect(id)
	var style: Array = STYLES.get(id, HOUSE)
	var x := cell.x
	var y := cell.y
	var o := n.position
	if y == r.end.y - 1:
		_paint_wall(n, Vector2(x, y + 1), Vector2(x + 1, y + 1), style[0].darkened(0.08),
				_map.get_char(cell) == "D", (x - r.position.x) % 2 == 1)
	if x == r.end.x - 1:
		_paint_wall(n, Vector2(x + 1, y + 1), Vector2(x + 1, y), style[0].darkened(0.28),
				_map.get_char(cell) == "D", (y - r.position.y) % 2 == 1)
	var h00 := _roof_height(x, y, r)
	var h10 := _roof_height(x + 1, y, r)
	var h11 := _roof_height(x + 1, y + 1, r)
	var h01 := _roof_height(x, y + 1, r)
	var slope := (h00 + h01 - h10 - h11) / (ROOF_STEP * 2.0) * 0.14 \
			+ (h01 + h11 - h00 - h10) / (ROOF_STEP * 2.0) * 0.06
	var roof: Color = style[1]
	roof = roof.darkened(slope) if slope > 0.0 else roof.lightened(-slope)
	var points := PackedVector2Array([_iso(x, y, h00) - o, _iso(x + 1, y, h10) - o,
			_iso(x + 1, y + 1, h11) - o, _iso(x, y + 1, h01) - o])
	n.draw_primitive(points, PackedColorArray([roof, roof, roof, roof]), PackedVector2Array())
	n.draw_line(points[3], points[2], roof.darkened(0.2), 1.0)
## Clocher, croix ou cheminée, dessinés au-dessus du toit.
func _paint_crown(n: Node2D, id: String) -> void:
	var r := _map.get_rect(id)
	var style: Array = STYLES.get(id, HOUSE)
	var top := Vector2(0, -_roof_height(r.position.x + (r.size.x >> 1), r.position.y + (r.size.y >> 1), r))
	if id == "eglise":
		n.draw_rect(Rect2(top + Vector2(-7, -34), Vector2(14, 34)), style[0])
		n.draw_colored_polygon(PackedVector2Array([top + Vector2(-9, -34), top + Vector2(9, -34),
				top + Vector2(0, -52)]), style[1])
		n.draw_line(top + Vector2(0, -52), top + Vector2(0, -64), Color("f1c40f"), 2.0)
		n.draw_line(top + Vector2(-4, -60), top + Vector2(4, -60), Color("f1c40f"), 2.0)
	elif id == "clinique":
		n.draw_rect(Rect2(top + Vector2(-9, -12), Vector2(18, 6)), Color("d63031"))
		n.draw_rect(Rect2(top + Vector2(-3, -18), Vector2(6, 18)), Color("d63031"))
	else:
		n.draw_rect(Rect2(top + Vector2(8, -14), Vector2(6, 14)), Color("7d5a4f"))
		for i in 4:
			var t := fmod(_elapsed * 0.3 + i * 0.25, 1.0)
			n.draw_circle(top + Vector2(11 + sin(t * 4.0) * 3.0 + t * 9.0, -16 - t * 28.0),
					2.0 + t * 4.0, Color(0.9, 0.9, 0.92, 0.45 * (1.0 - t)))


## Mur entre deux coins au sol, avec porte ou fenêtre.
func _paint_wall(n: Node2D, from: Vector2, to: Vector2, color: Color, door: bool, window: bool) -> void:
	var a := _iso(from.x, from.y) - n.position
	var b := _iso(to.x, to.y) - n.position
	var up := Vector2(0, -WALL_H)
	n.draw_colored_polygon(PackedVector2Array([a, b, b + up, a + up]), color)
	if door or window:
		var low := 0.0 if door else 0.35
		var high := 0.75 if door else 0.72
		var fill := Color("6b4226") if door else Color("8fc3dc")
		var p := a.lerp(b, 0.22)
		var q := a.lerp(b, 0.78)
		n.draw_colored_polygon(PackedVector2Array([p + up * low, q + up * low, q + up * high,
				p + up * high]), fill)


func _paint_tree(n: Node2D, pine: bool, variant: int) -> void:
	var green := Color("2f6b3a") if pine else Color("3f8c46")
	green = green.lightened(variant * 0.05)
	n.draw_circle(Vector2(3, 1), 7.0, Color(0, 0, 0, 0.18))
	n.draw_rect(Rect2(-2, -9, 4, 9), Color("6e4a2f"))
	if pine:
		for i in 3:
			var base := -6.0 - i * 8.0
			n.draw_colored_polygon(PackedVector2Array([Vector2(-11 + i * 2, base),
					Vector2(11 - i * 2, base), Vector2(0, base - 14)]), green.lightened(i * 0.07))
	else:
		n.draw_circle(Vector2(-5, -13), 8.0, green.darkened(0.1))
		n.draw_circle(Vector2(5, -14), 8.0, green)
		n.draw_circle(Vector2(0, -20), 9.0, green.lightened(0.12))


func _paint_lamp(n: Node2D) -> void:
	n.draw_line(Vector2.ZERO, Vector2(0, -24), Color("2d3436"), 2.0)
	n.draw_circle(Vector2(0, -26), 8.0, Color(1.0, 0.9, 0.5, 0.25))
	n.draw_circle(Vector2(0, -26), 3.0, Color("ffe27a"))


func _paint_grave(n: Node2D) -> void:
	n.draw_rect(Rect2(-4, -10, 8, 10), Color("a4a9ae"))
	n.draw_circle(Vector2(0, -10), 4.0, Color("a4a9ae"))
	n.draw_line(Vector2(0, -11), Vector2(0, -4), Color("6c7075"), 1.0)


func _paint_reeds(n: Node2D) -> void:
	for i in 4:
		var foot := Vector2(i * 4 - 6, i % 2 * 2)
		n.draw_line(foot, foot + Vector2(i - 2, -12), Color("a9b665"), 1.0)
		n.draw_circle(foot + Vector2(i - 2, -12), 1.5, Color("7a4f2b"))


func _paint_fountain(n: Node2D) -> void:
	n.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	n.draw_circle(Vector2.ZERO, 30.0, Color("b7b2a6"))
	n.draw_circle(Vector2.ZERO, 24.0, Color("5aa7d8"))
	n.draw_set_transform(Vector2.ZERO)
	n.draw_rect(Rect2(-4, -22, 8, 22), Color("cfcabd"))
	n.draw_circle(Vector2(0, -24), 6.0, Color("cfcabd"))
	for side: int in [-1, 1]:
		n.draw_arc(Vector2(side * 8, -22), 9.0, PI, TAU, 10, Color("d6f0ff"), 1.5)


func _paint_bench(n: Node2D) -> void:
	n.draw_line(Vector2(-10, -5), Vector2(8, 4), Color("8b5a2b"), 4.0)
	n.draw_line(Vector2(-10, -11), Vector2(8, -2), Color("a66f3a"), 3.0)


func _paint_parasol(n: Node2D, i: int) -> void:
	var color: Color = [Color("e74c3c"), Color("3498db"), Color("f39c12")][i % 3]
	n.draw_line(Vector2.ZERO, Vector2(0, -20), Color("eeeeee"), 2.0)
	n.draw_colored_polygon(PackedVector2Array([Vector2(-15, -17), Vector2(0, -28), Vector2(15, -17),
			Vector2(0, -20)]), color)
	n.draw_rect(Rect2(8, -2, 14, 5), color.lightened(0.4))


# --- Personnages ---

func _build_tokens() -> void:
	var index := 0
	for id: String in _replay._people:
		var token := Item.new()
		token.painter = _paint_person.bind(Color.from_hsv(fmod(index * 0.618, 1.0), 0.65, 0.9))
		_objects.add_child(token)
		_tokens[id] = token
		index += 1


func _paint_person(n: Node2D, color: Color) -> void:
	n.draw_circle(Vector2(0, 0), 5.0, Color(0, 0, 0, 0.25))
	n.draw_line(Vector2(-2, 0), Vector2(-2, -6), Color("2d3436"), 2.5)
	n.draw_line(Vector2(2, 0), Vector2(2, -6), Color("2d3436"), 2.5)
	n.draw_rect(Rect2(-5, -16, 10, 11), color)
	n.draw_circle(Vector2(0, -20), 4.5, Color("f1c9a5"))


# --- Étiquettes et debug, toujours au premier plan ---

func _paint_overlay(n: Node2D) -> void:
	if _debug:
		for x in _map.WIDTH + 1:
			n.draw_line(_iso(x, 0), _iso(x, _map.HEIGHT), Color(0, 0, 0, 0.2))
		for y in _map.HEIGHT + 1:
			n.draw_line(_iso(0, y), _iso(_map.WIDTH, y), Color(0, 0, 0, 0.2))
		for id: String in _map.locations:
			var door := _map.get_entrance(id)
			n.draw_circle(_iso(door.x + 0.5, door.y + 0.5), 5.0, Color.WHITE)
		for i in range(1, _path.size()):
			n.draw_line(_iso(_path[i - 1].x + 0.5, _path[i - 1].y + 0.5),
					_iso(_path[i].x + 0.5, _path[i].y + 0.5), Color.RED, 3.0)
		for point: Vector2i in [_point_a, _point_b]:
			if point != NO_CELL:
				n.draw_circle(_iso(point.x + 0.5, point.y + 0.5), 6.0, Color.RED)
	var sealed: String = _replay.sealed_place()
	if not sealed.is_empty():
		# Rubalise autour du lieu : aucun contenu violent.
		var area := Rect2(_map.get_rect(sealed)).grow(1.0)
		var corners: Array[Vector2] = [area.position, Vector2(area.end.x, area.position.y), area.end,
				Vector2(area.position.x, area.end.y)]
		for i in 4:
			var a := corners[i]
			var b := corners[(i + 1) % 4]
			n.draw_dashed_line(_iso(a.x, a.y, 6.0), _iso(b.x, b.y, 6.0), Color("ffd21f"), 3.0, 8.0)
	var hovered := _location_under(get_global_mouse_position())
	for id: String in _map.locations:
		if not _debug and id != hovered:
			continue
		var r := _map.get_rect(id)
		var lift := WALL_H + 30.0 if _map.locations[id]["indoor"] else 0.0
		var spot := _iso(r.position.x + r.size.x / 2.0, r.position.y + r.size.y / 2.0, lift)
		_label(n, spot, id if _debug else str(_map.locations[id]["name"]), Color.WHITE)
		if id == hovered:
			var names: PackedStringArray = []
			for who: String in _tokens:
				if _replay.inside_of(who, _replay._time) == id:
					names.append(_replay._people[who]["name"])
			for i in names.size():
				_label(n, spot + Vector2(0, (i + 1) * 15.0 / _camera.zoom.x), names[i], Color("ffe27a"))
	for id: String in _tokens:
		if not _tokens[id].visible:
			continue
		_label(n, _tokens[id].position + Vector2(0, -30), _replay._people[id]["name"], Color("ffe27a"))


## Texte de taille constante à l'écran, quel que soit le zoom.
func _label(n: Node2D, at: Vector2, text: String, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	n.draw_set_transform(at, 0.0, Vector2.ONE / _camera.zoom.x)
	var origin := Vector2(-width / 2.0, 0)
	n.draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, 5, Color.BLACK)
	n.draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, color)
	n.draw_set_transform(Vector2.ZERO)


# --- Ambiance et survol ---

## Lieu sous la souris, en tenant compte de la hauteur des bâtiments.
func _location_under(pos: Vector2) -> String:
	for height: float in [36.0, 24.0, 12.0, 0.0]:
		var id := _map.get_location_id_at(_screen_to_cell(pos + Vector2(0, height)))
		if not id.is_empty() and (height == 0.0 or _map.locations[id]["indoor"]):
			return id
	return ""


func _update_ambiance(delta: float) -> void:
	_elapsed += delta
	var hour: float = _replay.hour()
	# Nuit de 21 h à 5 h, avec transitions à l'aube et au crépuscule.
	_night = maxf(smoothstep(18.0, 21.0, hour), 1.0 - smoothstep(5.0, 7.5, hour))
	var dusk := maxf(0.0, 1.0 - absf(hour - 19.0) / 1.5) + maxf(0.0, 1.0 - absf(hour - 6.5) / 1.5)
	var tint := Color.WHITE.lerp(DUSK_TINT, dusk * 0.7).lerp(NIGHT_TINT, _night)
	var kind: String = _replay.weather()
	if kind != "clear":
		tint = tint.darkened(0.22 if kind == "rain" else 0.1)
	self_modulate = tint
	_objects.modulate = tint
	_sky.weather = kind
	_glow.queue_redraw()
	for item in _animated:
		item.queue_redraw()


func _register_windows(cell: Vector2i, id: String) -> void:
	if not _map.locations[id]["lit_at_night"] or _map.get_char(cell) == "D":
		return
	var r := _map.get_rect(id)
	if cell.y == r.end.y - 1 and (cell.x - r.position.x) % 2 == 1:
		_windows.append(_iso(cell.x + 0.5, cell.y + 1.0, WALL_H * 0.53))
	if cell.x == r.end.x - 1 and (cell.y - r.position.y) % 2 == 1:
		_windows.append(_iso(cell.x + 1.0, cell.y + 0.5, WALL_H * 0.53))


func _paint_glow(n: Node2D) -> void:
	if _night <= 0.01:
		return
	for lamp in _lamps:
		for i in 3:
			n.draw_circle(lamp, 6.0 + i * 9.0, Color(1.0, 0.75, 0.3, 0.11 * _night))
		n.draw_circle(lamp, 3.0, Color(1.0, 0.92, 0.6, _night))
	for window in _windows:
		n.draw_circle(window, 9.0, Color(1.0, 0.7, 0.25, 0.14 * _night))
		n.draw_rect(Rect2(window - Vector2(3, 4), Vector2(6, 8)), Color(0.9, 0.65, 0.25, 0.8 * _night))


func _near_building(cell: Vector2i) -> bool:
	for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
		if _map.get_char(cell + step) == "#":
			return true
	return false


func _paint_bush(n: Node2D, variant: int) -> void:
	n.draw_circle(Vector2(-3, -3), 4.5, Color("3d8a44"))
	n.draw_circle(Vector2(3, -4), 5.0, Color("4a9c4f"))
	var flower: Color = [Color("ff7aa8"), Color("ffd24a"), Color("c99bff")][variant]
	for offset: Vector2 in [Vector2(-4, -5), Vector2(1, -7), Vector2(5, -3)]:
		n.draw_circle(offset, 1.4, flower)


func _paint_boat(n: Node2D, i: int) -> void:
	var bob := Vector2(0, sin(_elapsed * 1.5 + i) * 2.0)
	n.draw_colored_polygon(PackedVector2Array([bob + Vector2(-16, -5), bob + Vector2(16, -5),
			bob + Vector2(10, 3), bob + Vector2(-11, 3)]), Color("8b4a2b"))
	n.draw_line(bob + Vector2(0, -5), bob + Vector2(0, -32), Color("5c3b22"), 2.0)
	n.draw_colored_polygon(PackedVector2Array([bob + Vector2(2, -31), bob + Vector2(16, -9),
			bob + Vector2(2, -9)]), Color("f7f3e8"))
