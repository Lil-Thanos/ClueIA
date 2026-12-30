class_name GridMap2D
extends RefCounted
## Charge la carte ASCII et les lieux, puis calcule les chemins (sans diagonales).

const LAYOUT_PATH := "res://data/map_layout.txt"
const LOCATIONS_PATH := "res://data/locations.json"
const WIDTH := 96
const HEIGHT := 56
const LEGEND := ".=:fD#~Tsm+"
const BLOCKED := "#~T+"

var rows: PackedStringArray = []
var tile_size: int = 16
var locations: Dictionary = {} ## id -> dictionnaire du lieu
var location_list: Array = [] ## ordre du fichier, doublons compris
var errors: PackedStringArray = []
var astar := AStarGrid2D.new()


func load_map() -> bool:
	errors.clear()
	var text := FileAccess.get_file_as_string(LAYOUT_PATH).replace("\r", "")
	rows = text.trim_suffix("\n").split("\n")
	if rows.size() != HEIGHT:
		errors.append("La carte doit avoir %d lignes (%d trouvées)" % [HEIGHT, rows.size()])
	for y in rows.size():
		if rows[y].length() != WIDTH:
			errors.append("Ligne %d : %d colonnes au lieu de %d" % [y + 1, rows[y].length(), WIDTH])
		for c in rows[y]:
			if not LEGEND.contains(c):
				errors.append("Ligne %d : caractère inconnu « %s »" % [y + 1, c])
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOCATIONS_PATH))
	if not data is Dictionary:
		errors.append("locations.json illisible")
		return false
	tile_size = int(data["tile_size"])
	location_list = data["locations"]
	locations.clear()
	for loc: Dictionary in location_list:
		locations[loc["id"]] = loc
	_build_astar()
	return errors.is_empty()


func _build_astar() -> void:
	astar.region = Rect2i(0, 0, WIDTH, HEIGHT)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()
	for y in HEIGHT:
		for x in WIDTH:
			var cell := Vector2i(x, y)
			astar.set_point_solid(cell, not is_walkable(cell))


func get_char(cell: Vector2i) -> String:
	if cell.y < 0 or cell.y >= rows.size() or cell.x < 0 or cell.x >= rows[cell.y].length():
		return ""
	return rows[cell.y][cell.x]


func is_walkable(cell: Vector2i) -> bool:
	var c := get_char(cell)
	return not c.is_empty() and not BLOCKED.contains(c)


func get_rect(id: String) -> Rect2i:
	var r: Dictionary = locations[id]["rect"]
	return Rect2i(int(r["x"]), int(r["y"]), int(r["w"]), int(r["h"]))


func get_entrance(id: String) -> Vector2i:
	var e: Array = locations[id]["entrances"][0]
	return Vector2i(int(e[0]), int(e[1]))


func get_location_id_at(cell: Vector2i) -> String:
	for id: String in locations:
		if get_rect(id).has_point(cell):
			return id
	return ""


func find_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	if not is_walkable(from_cell) or not is_walkable(to_cell):
		return []
	return astar.get_id_path(from_cell, to_cell)


func get_path_cells(from_loc: String, to_loc: String) -> Array[Vector2i]:
	return find_path(get_entrance(from_loc), get_entrance(to_loc))


## Longueur en cases, ou -1 s'il n'existe aucun chemin.
func path_cost(from_loc: String, to_loc: String) -> int:
	return get_path_cells(from_loc, to_loc).size() - 1


func cell_to_world(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * tile_size


func world_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i((pos / tile_size).floor())
