class_name ReplicationStage
extends Node3D
## Animation der Replikation: Aus einer Doppelhelix werden zwei.
##
## Die Helikase fährt an der DNA entlang und trennt die Stränge. An jedem
## alten Strang (grau) entsteht ein neuer Gegenstrang (türkis). Jede der
## beiden Kopien besteht am Ende aus einem alten und einem neuen Strang.
##
## Mit einer Fehlerrate über null baut die Polymerase ab und zu eine
## falsche Base ein. Das Korrekturlesen entfernt die meisten davon wieder.
##
## Vereinfacht: Beide neuen Stränge wachsen hier gleich schnell hinter der
## Helikase. In der Zelle entsteht einer davon in kurzen Stücken
## (Okazaki-Fragmente). Die Fehlerrate ist zum Zuschauen stark überhöht.

signal status_changed(text: String)
signal stats_changed(copied: int, errors: int, repaired: int, remaining: int)
## remaining_errors: ein Eintrag pro gebliebenem Fehler mit "index",
## "daughter" (0 oder 1) und "coding_base". Das ist die Base, die nach der
## nächsten Teilung an dieser Stelle im gezeigten Strang steht.
signal finished(remaining_errors: Array)

## Abstand der beiden Kopien von der Mittelachse.
const SEPARATION := 2.6
## Über so viele Basenpaare hinter der Helikase laufen die Kopien auseinander.
const FORK_ZONE := 10.0
const PAIRS_PER_SECOND := 6.0
## So lange bleibt ein Fehler sichtbar, bevor das Korrekturlesen eingreift.
const REPAIR_DELAY := 0.9
## Anteil der Fehler, den das Korrekturlesen in dieser Animation erwischt.
const REPAIR_CHANCE := 0.9
const VIEW_HALF_HEIGHT := 5.0
const RISE := 0.34

## Wahrscheinlichkeit für eine falsche Base pro kopierter Base (0 bis 1).
var error_rate: float = 0.0
var proofreading: bool = true
## Tempo als Faktor: 1 ist normal, 2 doppelt so schnell.
var speed: float = 1.0
var playing: bool = false
var show_letters: bool = true:
	set(value):
		show_letters = value
		for helix in _all_helices():
			helix.show_letters = value
var rng := RandomNumberGenerator.new()

var _sequence: DnaSequence
var _parent: HelixBuilder
var _daughters: Array[HelixBuilder] = []
var _helicase: Node3D
var _pair_total: int = 0
var _progress: float = 0.0
var _revealed: int = 0
## So viele Basenpaare haben ihren Endabstand schon erreicht.
var _settled: int = 0
var _done: bool = false
var _errors: int = 0
var _repaired: int = 0
var _remaining: Array = []
## Fehler, die das Korrekturlesen gleich beheben wird.
var _pending_repairs: Array = []
## Grüne Markierungen behobener Fehler, die gleich verschwinden.
var _fading_marks: Array = []
## Alle Markierungen mit ihrer Kopie und Stelle. Sie hängen an der Helix,
## nicht am Basenpaar, und müssen beim Auseinanderlaufen mitwandern.
var _tracked_marks: Array = []


func _ready() -> void:
	rng.randomize()


func _process(delta: float) -> void:
	if playing:
		advance(delta)


## Bereitet die Animation für eine Sequenz vor. Sie startet erst mit play().
func setup(sequence: DnaSequence) -> void:
	clear()
	_sequence = sequence.copy()
	_pair_total = _sequence.length()
	var first := _sequence.bases
	var second := _sequence.complement_strand()

	_parent = _add_helix("Ausgangs-DNA", [HelixBuilder.BACKBONE_COLOR, HelixBuilder.BACKBONE_COLOR])
	_parent.build_strands(first, second)
	# Kopie 1 behält den ersten alten Strang, Kopie 2 den zweiten.
	_daughters = [
		_add_helix("Kopie_1", [HelixBuilder.BACKBONE_COLOR, HelixBuilder.NEW_STRAND_COLOR]),
		_add_helix("Kopie_2", [HelixBuilder.NEW_STRAND_COLOR, HelixBuilder.BACKBONE_COLOR]),
	]
	for daughter in _daughters:
		daughter.build_strands(first, second)
		for index in _pair_total:
			daughter.set_pair_visible(index, false)

	_helicase = Node3D.new()
	_helicase.name = "Helikase"
	add_child(_helicase)
	var body := Shapes.sphere(_helicase, Vector3.ZERO, Shapes.sphere_mesh(1.0, 32), Shapes.glass(Color(1.0, 0.75, 0.3)))
	body.scale = Vector3(0.9, 1.6, 1.6)
	Shapes.label(_helicase, Vector3(0.0, 2.1, 0.0), "Helikase", Color(1.0, 0.9, 0.7), 48, 0.005)
	_helicase.position = Vector3(_x_of(0.0) - 0.5, 0.0, 0.0)

	_progress = 0.0
	_revealed = 0
	_settled = 0
	_done = false
	playing = false
	_emit_stats()
	status_changed.emit("Bereit. Start kopiert die DNA. Grau sind die alten Stränge, türkis die neuen.")


func play() -> void:
	if _sequence == null:
		return
	if _done:
		setup(_sequence)
	if _progress <= 0.0:
		status_changed.emit("Die Helikase trennt die beiden Stränge. An jedem alten Strang baut eine Polymerase den neuen Gegenstrang.")
	playing = true


func pause() -> void:
	playing = false


func restart() -> void:
	if _sequence != null:
		setup(_sequence)


func is_done() -> bool:
	return _done


## Entfernt alles, was die Animation aufgebaut hat.
func clear() -> void:
	playing = false
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_parent = null
	_daughters.clear()
	_helicase = null
	_errors = 0
	_repaired = 0
	_remaining.clear()
	_pending_repairs.clear()
	_fading_marks.clear()
	_tracked_marks.clear()
	_done = false


## Wo sich gerade etwas tut. Die Kamera fährt dieser Stelle hinterher.
func focus_x() -> float:
	return _helicase.position.x if _helicase != null else 0.0


func revealed_count() -> int:
	return _revealed


func remaining_errors() -> Array:
	return _remaining.duplicate()


func error_count() -> int:
	return _errors


func repaired_count() -> int:
	return _repaired


## Die Basen des neuen Strangs einer Kopie, so wie sie gerade dastehen.
func daughter(index: int) -> HelixBuilder:
	return _daughters[index]


## Spielt die Animation um delta Sekunden weiter. Läuft auch ohne
## Bildschirm, das nutzen die Tests.
func advance(delta: float) -> void:
	if _sequence == null or _done:
		return
	_update_repairs(delta * speed)
	# Nach dem letzten Basenpaar läuft die Zeit weiter, bis die Kopien ganz
	# getrennt sind.
	var end := _pair_total + FORK_ZONE
	_progress = minf(_progress + delta * speed * PAIRS_PER_SECOND, end)
	while _revealed < mini(int(_progress), _pair_total):
		_copy_pair(_revealed)
		_revealed += 1
		_emit_stats()
	_update_fork()
	if _progress >= end and _pending_repairs.is_empty():
		_finish()


# ---------------------------------------------------------------------------
# Kopieren
# ---------------------------------------------------------------------------

## Die Helikase hat ein Basenpaar getrennt: Es verschwindet aus der
## Ausgangs-DNA und erscheint in beiden Kopien.
func _copy_pair(index: int) -> void:
	_parent.set_pair_visible(index, false)
	if index + 1 < _pair_total:
		_parent.set_link_visible(index + 1, false)
	for copy in 2:
		_daughters[copy].set_pair_visible(index, true)
		# In Kopie 1 ist Strang 1 neu, in Kopie 2 ist es Strang 0.
		var new_strand := 1 if copy == 0 else 0
		var correct := _sequence.complement_strand()[index] if new_strand == 1 else _sequence.base_at(index)
		if rng.randf() < error_rate:
			_make_error(copy, index, new_strand, correct)


func _make_error(copy: int, index: int, new_strand: int, correct: String) -> void:
	var others := DnaSequence.VALID_BASES.replace(correct, "")
	var wrong: String = others[rng.randi_range(0, others.length() - 1)]
	_errors += 1
	_daughters[copy].set_strand_base(index, new_strand, wrong)
	var mark := _daughters[copy].mark_range(index, 1, HelixBuilder.MARK_REMOVED)
	_tracked_marks.append({"mark": mark, "copy": copy, "index": index})
	var error := {
		"copy": copy, "index": index, "strand": new_strand,
		"correct": correct, "wrong": wrong, "mark": mark, "time_left": REPAIR_DELAY,
	}
	status_changed.emit("Position %d, Kopie %d: Die Polymerase baut %s statt %s ein." % [index + 1, copy + 1, wrong, correct])
	if proofreading and rng.randf() < REPAIR_CHANCE:
		_pending_repairs.append(error)
	else:
		# Der Fehler bleibt. Im gezeigten Strang steht nach der nächsten
		# Teilung die falsche Base selbst (Kopie 2) oder ihr Partner (Kopie 1).
		_remaining.append({
			"index": index,
			"daughter": copy,
			"coding_base": wrong if new_strand == 0 else DnaSequence.complement_of(wrong),
		})


func _update_repairs(delta: float) -> void:
	for error: Dictionary in _pending_repairs.duplicate():
		error["time_left"] -= delta
		if error["time_left"] > 0.0:
			continue
		_pending_repairs.erase(error)
		var helix: HelixBuilder = _daughters[error["copy"]]
		helix.set_strand_base(error["index"], error["strand"], error["correct"])
		helix.remove_mark(error["mark"])
		var fixed_mark := helix.mark_range(error["index"], 1, HelixBuilder.MARK_FIXED, false)
		_tracked_marks.append({"mark": fixed_mark, "copy": error["copy"], "index": error["index"]})
		_fading_marks.append({"helix": helix, "mark": fixed_mark, "time_left": 0.8})
		_repaired += 1
		status_changed.emit("Position %d, Kopie %d: Das Korrekturlesen entfernt %s und setzt %s ein." % [
			error["index"] + 1, error["copy"] + 1, error["wrong"], error["correct"]
		])
		_emit_stats()
	for entry: Dictionary in _fading_marks.duplicate():
		entry["time_left"] -= delta
		if entry["time_left"] <= 0.0:
			_fading_marks.erase(entry)
			(entry["helix"] as HelixBuilder).remove_mark(entry["mark"])


## Rückt Helikase und Kopien passend zum Fortschritt: Direkt hinter der
## Helikase liegen die Kopien noch übereinander, weiter hinten sind sie
## ganz getrennt.
func _update_fork() -> void:
	_helicase.position.x = _x_of(minf(_progress, _pair_total - 1.0) + 0.5)
	_helicase.visible = _progress < _pair_total
	for copy in 2:
		var helix := _daughters[copy]
		var direction := 1.0 if copy == 0 else -1.0
		# Nach oben in der Welt, umgerechnet in das liegende Koordinatensystem der Helix.
		var up_local := helix.global_basis.inverse() * Vector3.UP
		for index in range(_settled, _revealed):
			var apart := smoothstep(0.0, FORK_ZONE, _progress - index)
			helix.pair_node(index).position = up_local * (direction * SEPARATION * apart)
	# Basenpaare, die ihren Endabstand erreicht haben, bleiben ab jetzt stehen.
	while _settled < _revealed and _progress - _settled >= FORK_ZONE:
		_settled += 1
	for entry: Dictionary in _tracked_marks.duplicate():
		var mark: Variant = entry["mark"]
		if not is_instance_valid(mark):
			_tracked_marks.erase(entry)
			continue
		var helix := _daughters[entry["copy"]]
		var index: int = entry["index"]
		(mark as Node3D).position = helix.pair_center(index) + helix.pair_node(index).position


func _finish() -> void:
	_done = true
	playing = false
	_helicase.visible = false
	_emit_stats()
	if _errors == 0:
		status_changed.emit("Fertig: zwei identische Kopien. Jede besteht aus einem alten und einem neuen Strang.")
	elif _remaining.is_empty():
		status_changed.emit("Fertig: %d Fehler sind passiert, alle wurden behoben. Die Kopien sind identisch." % _errors)
	else:
		status_changed.emit(
			"Fertig: %d von %d Fehlern sind geblieben (rot). Wird die Zelle erneut geteilt, steht dort dauerhaft eine andere Base: eine Mutation." % [_remaining.size(), _errors]
		)
	finished.emit(remaining_errors())


func _emit_stats() -> void:
	stats_changed.emit(_revealed * 2, _errors, _repaired, _remaining.size())


func _add_helix(title: String, colors: Array[Color]) -> HelixBuilder:
	var helix := HelixBuilder.new()
	helix.name = title
	helix.backbone_colors = colors
	helix.show_letters = show_letters
	# Wie die Haupt-Helix liegt auch diese quer im Bild.
	helix.rotation_degrees = Vector3(0.0, 0.0, -90.0)
	add_child(helix)
	return helix


func _all_helices() -> Array[HelixBuilder]:
	var result: Array[HelixBuilder] = []
	if _parent != null:
		result.append(_parent)
	result.append_array(_daughters)
	return result


func _x_of(index: float) -> float:
	return (index - (_pair_total - 1) * 0.5) * RISE
