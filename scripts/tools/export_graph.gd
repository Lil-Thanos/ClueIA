extends SceneTree
## Génère data/map_graph.json à partir de la carte.

const MapScript := preload("res://scripts/map/grid_map.gd")
const OUTPUT_PATH := "res://data/map_graph.json"


func _init() -> void:
	var map := MapScript.new()
	if not map.load_map():
		printerr("\n".join(map.errors))
		quit(1)
		return
	var nodes: Array = []
	var costs: Dictionary = {}
	for a: String in map.locations:
		var rect := map.get_rect(a)
		var entrance := map.get_entrance(a)
		var center := rect.position + Vector2i(rect.size.x >> 1, rect.size.y >> 1)
		nodes.append({"id": a, "name": map.locations[a]["name"],
				"entrance": [entrance.x, entrance.y], "center": [center.x, center.y]})
		costs[a] = {}
		for b: String in map.locations:
			costs[a][b] = map.path_cost(a, b)
	var graph := {"grid": {"width": map.WIDTH, "height": map.HEIGHT, "tile_size": map.tile_size},
			"nodes": nodes, "travel_cost": costs}
	var file := FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	if file == null:
		printerr("Écriture impossible : ", OUTPUT_PATH)
		quit(1)
		return
	file.store_string(JSON.stringify(graph, "  ", false) + "\n")
	file.close()
	print("Graphe écrit : ", OUTPUT_PATH)
	quit(0)
