extends SceneTree
## Valide la carte, les lieux et le graphe. Code de sortie 1 en cas d'échec.

const MapScript := preload("res://scripts/map/grid_map.gd")
const GRAPH_PATH := "res://data/map_graph.json"
const EXPECTED_IDS: Array[String] = ["place_centrale", "commissariat", "bibliotheque", "cafe",
		"epicerie", "eglise", "parc", "ruelle", "entrepot", "maison_nord", "maison_est",
		"maison_ouest", "maison_sud", "mairie", "clinique", "motel", "bar", "salon_coiffure",
		"maison_dunes", "maison_port", "maison_phare", "cimetiere", "foret", "marais", "plage"]

var _failures := 0


func _init() -> void:
	var map := MapScript.new()
	map.load_map()
	_report("1. Grille 96×56 et légende", map.errors)
	if map.errors.is_empty():
		var id_errors := _check_ids(map)
		_report("2. Les 25 identifiants, sans doublon", id_errors)
		if id_errors.is_empty():
			_report("3. Rectangles sans chevauchement, dans la carte", _check_rects(map))
			_report("4. Entrées praticables et bien placées", _check_entrances(map))
			_report("5. Une porte par bâtiment", _check_doors(map))
			_report("6. Tous les lieux joignables", _check_reachable(map))
			_report("7. map_graph.json cohérent", _check_graph(map))
	print("RÉSULTAT : ", "OK" if _failures == 0 else "%d contrôle(s) en échec" % _failures)
	quit(0 if _failures == 0 else 1)


func _report(title: String, errors: PackedStringArray) -> void:
	print("[%s] %s" % ["OK" if errors.is_empty() else "ÉCHEC", title])
	for e in errors:
		print("    - ", e)
	if not errors.is_empty():
		_failures += 1


func _check_ids(map: MapScript) -> PackedStringArray:
	var out: PackedStringArray = []
	var found := map.location_list.map(func(l: Dictionary) -> String: return l["id"])
	for id in EXPECTED_IDS:
		if found.count(id) != 1:
			out.append("%s : présent %d fois" % [id, found.count(id)])
	if found.size() != EXPECTED_IDS.size():
		out.append("%d lieux au lieu de %d" % [found.size(), EXPECTED_IDS.size()])
	return out


func _check_rects(map: MapScript) -> PackedStringArray:
	var out: PackedStringArray = []
	var bounds := Rect2i(0, 0, map.WIDTH, map.HEIGHT)
	for i in EXPECTED_IDS.size():
		var rect := map.get_rect(EXPECTED_IDS[i])
		if not bounds.encloses(rect):
			out.append("%s sort de la carte" % EXPECTED_IDS[i])
		for j in range(i + 1, EXPECTED_IDS.size()):
			if rect.intersects(map.get_rect(EXPECTED_IDS[j])):
				out.append("%s chevauche %s" % [EXPECTED_IDS[i], EXPECTED_IDS[j]])
	return out


func _check_entrances(map: MapScript) -> PackedStringArray:
	var out: PackedStringArray = []
	for id in EXPECTED_IDS:
		var rect := map.get_rect(id)
		var list: Array = map.locations[id]["entrances"]
		if list.is_empty():
			out.append("%s : aucune entrée" % id)
			continue
		for e: Array in list:
			var cell := Vector2i(int(e[0]), int(e[1]))
			if not map.is_walkable(cell) or not rect.has_point(cell):
				out.append("%s : entrée %s invalide" % [id, cell])
			elif map.locations[id]["indoor"] and rect.grow(-1).has_point(cell):
				out.append("%s : entrée %s hors de la bordure" % [id, cell])
	return out


func _check_doors(map: MapScript) -> PackedStringArray:
	var out: PackedStringArray = []
	var total := 0
	var buildings := 0
	for id in EXPECTED_IDS:
		if not map.locations[id]["indoor"]:
			continue
		buildings += 1
		var rect := map.get_rect(id)
		var doors: Array[Vector2i] = []
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if map.get_char(Vector2i(x, y)) == "D":
					doors.append(Vector2i(x, y))
		if doors.size() != 1:
			out.append("%s : %d portes" % [id, doors.size()])
		elif doors[0] != map.get_entrance(id):
			out.append("%s : l'entrée n'est pas sur la porte" % id)
	for row in map.rows:
		total += row.count("D")
	if total != buildings:
		out.append("%d portes sur la carte pour %d bâtiments" % [total, buildings])
	return out


func _check_reachable(map: MapScript) -> PackedStringArray:
	var out: PackedStringArray = []
	for a in EXPECTED_IDS:
		for b in EXPECTED_IDS:
			if map.path_cost(a, b) < 0:
				out.append("%s → %s : aucun chemin" % [a, b])
	return out


func _check_graph(map: MapScript) -> PackedStringArray:
	var graph: Variant = JSON.parse_string(FileAccess.get_file_as_string(GRAPH_PATH))
	if not graph is Dictionary:
		return ["map_graph.json absent ou illisible : lancez export_graph.gd"]
	var out: PackedStringArray = []
	var costs: Dictionary = graph.get("travel_cost", {})
	for a in EXPECTED_IDS:
		for b in EXPECTED_IDS:
			var ab: int = int(costs.get(a, {}).get(b, -1))
			if ab != int(costs.get(b, {}).get(a, -1)) or ab != map.path_cost(a, b) or (a == b and ab != 0):
				out.append("%s → %s : coût incorrect (%d)" % [a, b, ab])
	return out
