class_name OrbitCamera
extends Node3D
## Kamera, die um einen Drehpunkt kreist.
##
## Linke Maustaste ziehen: frei drehen, ohne Anschlag. Mausrad: zoomen.
## Rechte oder mittlere Maustaste ziehen: Ansicht verschieben.
## Auf Touch-Geräten: ein Finger dreht, zwei Finger zoomen und verschieben.
## Taste R: Ansicht zurücksetzen.
##
## Die Kamera kennt die freie Fläche neben den Bedienfeldern und rückt die
## Helix in deren Mitte, egal welches Format das Fenster hat.

@export var distance: float = 10.0
@export var min_distance: float = 3.0
@export var max_distance: float = 80.0
## Blickrichtung beim Start und nach dem Zurücksetzen.
@export var start_yaw_degrees: float = 0.0
@export var start_pitch_degrees: float = -12.0
## Grad Drehung pro Pixel Mausbewegung.
@export var rotate_speed: float = 0.35
@export var zoom_step: float = 1.12

## Wie weit sich der Drehpunkt entlang der Helix verschieben lässt.
var pan_limit: float = 0.0
## Wie weit sich der Drehpunkt quer zur Helix verschieben lässt.
var side_limit: float = 6.0
## true, solange die Kamera den Abstand selbst wählt. Wer am Mausrad dreht,
## behält danach seinen eigenen Abstand.
var auto_frame: bool = true

## Die aktuelle Drehung der Kamera um den Drehpunkt. Ein Quaternion kennt
## keine Sperre bei 90 Grad, die Ansicht lässt sich endlos weiterdrehen.
var orientation := Quaternion.IDENTITY
## true, solange die Kamera einer Animation hinterherfährt. Wer selbst
## verschiebt, übernimmt die Kontrolle.
var following: bool = true

## Mitte der freien Fläche, als Abweichung von der Bildmitte in Anteilen
## der Bildgröße. (0, 0) heißt: genau in der Mitte.
var _center_shift := Vector2.ZERO
## Halbe Höhe dessen, was ins Bild passen soll, und die Höhe seiner Mitte.
## Eine einzelne Helix ist rund 3,8 Einheiten dick und liegt auf Höhe 0.
var _content_half_height: float = 1.9
var _home := Vector3.ZERO
var _pan_tween: Tween
## Der Abstand, den die Kamera gerade zeigt. Er gleitet dem gewünschten
## Abstand in distance weich hinterher, damit das Mausrad nicht ruckt.
var _shown_distance: float = 10.0
## Finger, die gerade den Bildschirm berühren: Nummer des Fingers -> Position.
var _touches: Dictionary = {}
## Größe der freien Fläche als Anteil der Bildgröße.
var _free_share := Vector2.ONE
var _helix_length: float = 0.0
var _areas: Array[Rect2] = []
var _viewport_size_for_areas := Vector2.ONE
## Die freie Fläche, in der die Helix gerade sitzt.
var view_area := Rect2()

@onready var camera: Camera3D = $Kamera


func _ready() -> void:
	_shown_distance = distance
	set_view_angles(start_yaw_degrees, start_pitch_degrees)


func _process(delta: float) -> void:
	if is_equal_approx(_shown_distance, distance):
		return
	_shown_distance = lerpf(_shown_distance, distance, 1.0 - exp(-14.0 * delta))
	if absf(_shown_distance - distance) < 0.004:
		_shown_distance = distance
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		return
	if event is InputEventScreenDrag:
		_touch_drag(event)
		return
	# Ein Finger kommt zusätzlich als Mausbewegung an und dreht die Ansicht.
	# Liegen zwei Finger auf, zählt nur die Zwei-Finger-Geste.
	if _touches.size() >= 2 and event is InputEventMouse:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = clampf(distance / zoom_step, min_distance, max_distance)
			auto_frame = false
			_apply()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = clampf(distance * zoom_step, min_distance, max_distance)
			auto_frame = false
			_apply()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_rotate(event.relative)
		elif event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_pan(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		reset_view()


## Zwei Finger: Auseinanderziehen zoomt heran, Zusammenschieben heraus,
## gemeinsames Schieben verschiebt die Ansicht.
func _touch_drag(event: InputEventScreenDrag) -> void:
	if not _touches.has(event.index):
		_touches[event.index] = event.position - event.relative
	if _touches.size() != 2:
		_touches[event.index] = event.position
		return
	var other_index: int = -1
	for index: int in _touches:
		if index != event.index:
			other_index = index
	var other: Vector2 = _touches[other_index]
	var before: Vector2 = _touches[event.index]
	var after: Vector2 = event.position
	_touches[event.index] = after

	var old_spread := before.distance_to(other)
	var new_spread := after.distance_to(other)
	if old_spread > 1.0 and new_spread > 1.0:
		distance = clampf(distance * old_spread / new_spread, min_distance, max_distance)
		# Die Finger steuern den Abstand direkt, ohne Nachgleiten.
		_shown_distance = distance
		auto_frame = false
	# Die Mitte zwischen den Fingern wandert halb so weit wie der bewegte Finger.
	_pan((after - before) * 0.5)
	_apply()


## Dreht die Ansicht wie eine Kugel unter der Hand: waagerecht ziehen dreht
## um die senkrechte Bildachse, senkrecht ziehen um die waagerechte. Beide
## Achsen gehören zur Kamera, deshalb gibt es in keiner Richtung ein Ende.
func _rotate(mouse_motion: Vector2) -> void:
	var around_up := Quaternion(Vector3.UP, deg_to_rad(-mouse_motion.x * rotate_speed))
	var around_right := Quaternion(Vector3.RIGHT, deg_to_rad(-mouse_motion.y * rotate_speed))
	orientation = (orientation * around_up * around_right).normalized()
	_apply()


## Stellt die Blickrichtung über zwei Winkel ein: yaw dreht um die
## Hochachse, pitch kippt nach oben oder unten.
func set_view_angles(yaw: float, pitch: float) -> void:
	orientation = Quaternion.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))
	_apply()


## Verschiebt die Ansicht so, wie die Maus sich auf dem Bildschirm bewegt:
## nach rechts ziehen schiebt das Bild nach rechts, egal wie die Kamera
## gerade gedreht ist. Die Helix folgt dem Mauszeiger genau.
func _pan(mouse_motion: Vector2) -> void:
	var view_height := maxf(_viewport_size().y, 1.0)
	var world_per_pixel := 2.0 * _shown_distance * _half_height() / view_height
	# Rechts und oben aus Sicht der Kamera, nicht aus Sicht der Helix.
	var right := global_basis.x
	var up := global_basis.y
	var moved := position - right * mouse_motion.x * world_per_pixel + up * mouse_motion.y * world_per_pixel
	# Der Drehpunkt bleibt in der Nähe der Helix, damit sie nicht verloren geht.
	moved.x = clampf(moved.x, -pan_limit, pan_limit)
	var sideways := Vector2(moved.y - _home.y, moved.z).limit_length(side_limit)
	_stop_pan_tween()
	following = false
	position = Vector3(moved.x, _home.y + sideways.x, sideways.y)


## Fährt weich zu einer Stelle entlang der Helix, zum Beispiel zu einer
## Mutation. x ist die Position in Weltkoordinaten.
func pan_to(x: float, seconds: float = 0.6) -> void:
	_stop_pan_tween()
	var target := Vector3(clampf(x, -pan_limit, pan_limit), _home.y, 0.0)
	_pan_tween = create_tween()
	_pan_tween.tween_property(self, "position", target, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Folgt einer Animation entlang der Helix, solange der Nutzer nicht selbst
## verschoben hat. Jeden Frame mit der aktuellen Stelle aufrufen.
func follow(x: float, delta: float) -> void:
	if not following:
		return
	var target := clampf(x, -pan_limit, pan_limit)
	position.x = lerpf(position.x, target, clampf(delta * 3.0, 0.0, 1.0))


func _stop_pan_tween() -> void:
	if _pan_tween != null and _pan_tween.is_valid():
		_pan_tween.kill()
	_pan_tween = null


## Setzt Drehung, Abstand und Verschiebung auf den Anfang zurück.
func reset_view() -> void:
	_stop_pan_tween()
	_touches.clear()
	position = _home
	following = true
	auto_frame = true
	_fit()
	set_view_angles(start_yaw_degrees, start_pitch_degrees)


## Stellt die Kamera auf eine liegende Helix der Länge helix_length ein.
## half_height ist die halbe Höhe des Inhalts, center_y die Höhe seiner
## Mitte. Animationen mit mehreren Ebenen brauchen hier größere Werte.
func frame(helix_length: float, half_height: float = 1.9, center_y: float = 0.0) -> void:
	_stop_pan_tween()
	_helix_length = helix_length
	_content_half_height = half_height
	_home = Vector3(0.0, center_y, 0.0)
	pan_limit = helix_length * 0.5
	position = _home
	following = true
	auto_frame = true
	_choose_area()
	_fit()
	_apply()


## Teilt der Kamera mit, welche Teile des Bildes frei von Bedienfeldern
## sind. Sie nimmt die Fläche, in der die Helix am größten erscheint.
## Alle Angaben in denselben Einheiten, zum Beispiel Pixeln.
func set_view_areas(areas: Array[Rect2], viewport_size: Vector2) -> void:
	if areas.is_empty() or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	_areas = areas
	_viewport_size_for_areas = viewport_size
	_choose_area()
	if auto_frame:
		_fit()
	_apply()


func _choose_area() -> void:
	if _areas.is_empty():
		return
	var best := _areas[0]
	var best_score := _area_score(best)
	for index in range(1, _areas.size()):
		# Die erste Fläche gewinnt, solange eine andere nicht deutlich
		# besser ist. Das verhindert Springen bei kleinen Größenänderungen.
		var score := _area_score(_areas[index])
		if score > best_score * 1.25:
			best = _areas[index]
			best_score = score
	view_area = best
	_center_shift = (best.get_center() - _viewport_size_for_areas * 0.5) / _viewport_size_for_areas
	_free_share = (best.size / _viewport_size_for_areas).clamp(Vector2(0.05, 0.05), Vector2.ONE)


## Wie groß die Helix in einer Fläche erscheinen kann, in Pixeln pro Einheit.
func _area_score(area: Rect2) -> float:
	var shown_length := minf(_helix_length + 2.0, 16.0)
	return minf(area.size.x / shown_length, area.size.y / (_content_half_height * 2.0))


## Wählt den Abstand so, dass die Helix die freie Fläche gut füllt.
func _fit() -> void:
	if camera == null:
		return
	var aspect := _aspect()
	# Breite: die ganze Helix soll hineinpassen, aber nicht winzig werden.
	var width_distance := (_helix_length * 0.5 + 2.0) / (_half_height() * aspect * _free_share.x)
	# Höhe: der ganze Inhalt samt Buchstaben soll hineinpassen.
	var height_distance := _content_half_height / (_half_height() * _free_share.y)
	distance = clampf(maxf(clampf(width_distance, 7.0, 14.0), height_distance), min_distance, max_distance)
	# Automatisches Einpassen gilt sofort.
	_shown_distance = distance


func _apply() -> void:
	quaternion = orientation
	if camera == null:
		return
	camera.position = Vector3(0.0, 0.0, _shown_distance)
	var visible_height := 2.0 * _shown_distance * _half_height()
	var visible_width := visible_height * _aspect()
	# Die Kamera rückt zur Seite, dadurch landet die Helix in der freien Fläche.
	camera.h_offset = -_center_shift.x * visible_width
	camera.v_offset = _center_shift.y * visible_height


func _viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size


func _aspect() -> float:
	var size := _viewport_size()
	return size.x / maxf(size.y, 1.0)


func _half_height() -> float:
	return tan(deg_to_rad(camera.fov) * 0.5)
