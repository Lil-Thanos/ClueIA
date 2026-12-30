extends Control
## Pluie, brouillard et nuages, dessinés en espace écran.

const DROPS := 350
const FALL_SPEED := 700.0

var weather := "clear"
var _elapsed := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()


func _draw() -> void:
	var area := get_viewport_rect().size
	if weather == "rain":
		for i in DROPS:
			var x := fmod(i * 137.3, area.x)
			var y := fmod(i * 71.7 + _elapsed * FALL_SPEED, area.y)
			draw_line(Vector2(x, y), Vector2(x - 3, y + 12), Color(0.75, 0.85, 1.0, 0.45), 1.0)
	elif weather == "fog":
		draw_rect(Rect2(Vector2.ZERO, area), Color(0.8, 0.83, 0.86, 0.3))
		_puffs(Color(0.9, 0.92, 0.95, 0.07), 130.0)
	elif weather == "cloudy":
		_puffs(Color(0.1, 0.12, 0.2, 0.07), 100.0)


## Nappes qui dérivent lentement.
func _puffs(color: Color, radius: float) -> void:
	var area := get_viewport_rect().size
	for i in 9:
		var x := fmod(i * 317.0 + _elapsed * (12.0 + i), area.x + radius * 4.0) - radius * 2.0
		var y := fmod(i * 173.0, area.y)
		for j in 3:
			draw_circle(Vector2(x + j * radius * 0.8, y + (j % 2) * 30.0), radius, color)
