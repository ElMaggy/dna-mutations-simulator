class_name ReplicationStage
extends Node3D
## Animation der Replikation: Aus einer Doppelhelix werden zwei.
##
## 1. Die Helikase fährt an der DNA entlang und löst die Wasserstoffbrücken.
##    Die beiden alten Stränge (grau) laufen auseinander.
## 2. An jedem alten Strang baut eine Polymerase den Gegenstrang (türkis).
##    Sie kann nur in eine Richtung arbeiten. Am Leitstrang folgt sie der
##    Helikase ohne Pause. Am Folgestrang muss sie rückwärts arbeiten und
##    setzt immer wieder neu an: Dort entsteht der Strang in Stücken, den
##    Okazaki-Fragmenten.
## 3. Am Ende liegen zwei Kopien vor, jede aus einem alten und einem neuen
##    Strang.
##
## Mit einer Fehlerrate über null baut die Polymerase ab und zu eine
## falsche Base ein. Das Korrekturlesen entfernt die meisten davon wieder.
##
## Vereinfacht: Die Fragmente sind hier 8 Basen lang, in der Zelle 100 bis
## 2000. Primer und das Verkleben der Fragmente fehlen. Die Fehlerrate ist
## zum Zuschauen stark überhöht.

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
## So viele Basenpaare hinter der Helikase arbeitet die Polymerase am Leitstrang.
const LEADING_DELAY := 3.0
## Länge eines Okazaki-Fragments am Folgestrang.
const FRAGMENT_LENGTH := 8
## So lange wartet die Polymerase am Folgestrang, bis genug Strang frei liegt.
const LAGGING_DELAY := 2.0
## Am Folgestrang baut die Polymerase doppelt so schnell, um aufzuholen.
const LAGGING_STEP := 0.5
## So lange bleibt ein Fehler sichtbar, bevor das Korrekturlesen eingreift.
const REPAIR_DELAY := 0.9
## Anteil der Fehler, den das Korrekturlesen in dieser Animation erwischt.
const REPAIR_CHANCE := 0.9
const VIEW_HALF_HEIGHT := 5.0
const RISE := 0.34
## Kopie 0 behält den alten Strang 0 und bekommt Strang 1 neu: der
## Folgestrang. Kopie 1 behält Strang 1 und bekommt Strang 0 neu: der
## Leitstrang.
const NEW_STRAND := [1, 0]
const LAGGING_COPY := 0
const LEADING_COPY := 1

## Wahrscheinlichkeit für eine falsche Base pro kopierter Base (0 bis 1).
var error_rate: float = 0.0
var proofreading: bool = true
## Tempo als Faktor: 1 ist normal, 2 doppelt so schnell.
var speed: float = 1.0
var playing: bool = false
var show_letters: bool = true:
	set(value):
		show_letters = value
		for helix in _daughters:
			helix.show_letters = value
var rng := RandomNumberGenerator.new()

var _sequence: DnaSequence
var _daughters: Array[HelixBuilder] = []
var _helicase: Node3D
var _polymerases: Array[Node3D] = []
var _strand_labels: Array[Label3D] = []
var _pair_total: int = 0
var _progress: float = 0.0
## So viele Basenpaare hat die Helikase schon geöffnet.
var _opened: int = 0
## So viele Basenpaare haben ihren Endabstand schon erreicht.
var _settled: int = 0
## Pro Kopie und Basenpaar: Ist das neue Nukleotid schon eingebaut?
var _built: Array[PackedByteArray] = []
var _built_count: int = 0
var _end_progress: float = 0.0
var _fragment_announced: bool = false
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

	_daughters = [
		_add_helix("Kopie_1", [HelixBuilder.BACKBONE_COLOR, HelixBuilder.NEW_STRAND_COLOR]),
		_add_helix("Kopie_2", [HelixBuilder.NEW_STRAND_COLOR, HelixBuilder.BACKBONE_COLOR]),
	]
	_built = [PackedByteArray(), PackedByteArray()]
	for copy in 2:
		_daughters[copy].build_strands(first, second)
		_built[copy].resize(_pair_total)
		_built[copy].fill(0)
		# Am Anfang zeigt jede Kopie nur ihren alten Strang. Zusammen
		# ergeben die beiden alten Stränge die Ausgangs-DNA.
		for index in _pair_total:
			_daughters[copy].set_half_visible(index, NEW_STRAND[copy], false)
	_show_parent_bonds(0)

	_helicase = _build_enzyme("Helikase", Color(1.0, 0.75, 0.3), Vector3(0.6, 1.3, 1.3), 1.75)
	_polymerases = [
		_build_enzyme("Polymerase", Color(0.45, 0.9, 0.85), Vector3(0.8, 0.8, 0.8), 1.15),
		_build_enzyme("Polymerase", Color(0.45, 0.9, 0.85), Vector3(0.8, 0.8, 0.8), -1.15),
	]
	for polymerase in _polymerases:
		polymerase.visible = false
	_strand_labels = [
		Shapes.label(self, Vector3.ZERO, "Folgestrang: entsteht in Stücken", Color(0.75, 0.95, 0.92), 44, 0.005),
		Shapes.label(self, Vector3.ZERO, "Leitstrang: entsteht am Stück", Color(0.75, 0.95, 0.92), 44, 0.005),
	]
	for label in _strand_labels:
		label.visible = false

	# Die letzte Base des Folgestrangs wird als letzte eingebaut.
	_end_progress = 0.0
	for index in _pair_total:
		_end_progress = maxf(_end_progress, maxf(_build_time(LAGGING_COPY, index), _build_time(LEADING_COPY, index)))
	_end_progress = maxf(_end_progress, _pair_total) + FORK_ZONE

	_progress = 0.0
	_opened = 0
	_settled = 0
	_built_count = 0
	_fragment_announced = false
	_done = false
	playing = false
	_update_fork()
	_emit_stats()
	status_changed.emit("Bereit. Start kopiert die DNA. Grau sind die alten Stränge, türkis die neuen.")


func play() -> void:
	if _sequence == null:
		return
	if _done:
		setup(_sequence)
	if _progress <= 0.0:
		status_changed.emit("Die Helikase löst die Wasserstoffbrücken und trennt die beiden Stränge. An jedem alten Strang baut eine Polymerase den neuen Gegenstrang.")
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
	_daughters.clear()
	_polymerases.clear()
	_strand_labels.clear()
	_helicase = null
	_errors = 0
	_repaired = 0
	_built_count = 0
	_remaining.clear()
	_pending_repairs.clear()
	_fading_marks.clear()
	_tracked_marks.clear()
	_done = false


## Wo sich gerade etwas tut. Die Kamera fährt dieser Stelle hinterher.
func focus_x() -> float:
	return _helicase.position.x - 1.5 if _helicase != null else 0.0


## So viele Basenpaare hat die Helikase schon geöffnet.
func opened_count() -> int:
	return _opened


## So viele neue Nukleotide sind schon eingebaut, beide Kopien zusammen.
func built_count() -> int:
	return _built_count


func is_built(copy: int, index: int) -> bool:
	return _built[copy][index] == 1


func remaining_errors() -> Array:
	return _remaining.duplicate()


func error_count() -> int:
	return _errors


func repaired_count() -> int:
	return _repaired


## Eine der beiden Kopien: 0 mit dem Folgestrang, 1 mit dem Leitstrang.
func daughter(index: int) -> HelixBuilder:
	return _daughters[index]


## Spielt die Animation um delta Sekunden weiter. Läuft auch ohne
## Bildschirm, das nutzen die Tests.
func advance(delta: float) -> void:
	if _sequence == null or _done:
		return
	_update_repairs(delta * speed)
	_progress = minf(_progress + delta * speed * PAIRS_PER_SECOND, _end_progress)

	# 1. Die Helikase öffnet weitere Basenpaare.
	var opened := mini(int(_progress), _pair_total)
	if opened != _opened:
		_opened = opened
		_show_parent_bonds(_opened)

	# 2. Die Polymerasen bauen alles ein, wofür die Zeit gekommen ist.
	var built_before := _built_count
	for copy in 2:
		for index in _pair_total:
			if _built[copy][index] == 0 and _build_time(copy, index) <= _progress:
				_build_nucleotide(copy, index)
	if _built_count != built_before:
		_emit_stats()

	_update_fork()
	if _progress >= _end_progress and _pending_repairs.is_empty():
		_finish()


# ---------------------------------------------------------------------------
# Ablauf
# ---------------------------------------------------------------------------

## Zu welchem Fortschritt das neue Nukleotid an einer Stelle eingebaut wird.
## Am Leitstrang kurz nach der Helikase, der Reihe nach. Am Folgestrang
## stückweise: Erst wenn ein ganzes Fragment frei liegt, arbeitet sich die
## Polymerase von dessen vorderem Ende rückwärts durch.
func _build_time(copy: int, index: int) -> float:
	if copy == LEADING_COPY:
		return index + LEADING_DELAY
	var fragment_end := mini((index / FRAGMENT_LENGTH + 1) * FRAGMENT_LENGTH, _pair_total)
	return fragment_end + LAGGING_DELAY + (fragment_end - 1 - index) * LAGGING_STEP


## Die Wasserstoffbrücken der noch ungeöffneten Ausgangs-DNA. Sie hängen an
## Kopie 0, weil dort beide alten Stränge geometrisch aufeinandertreffen.
func _show_parent_bonds(opened: int) -> void:
	var helix := _daughters[0]
	for index in _pair_total:
		helix.set_bonds_forced(index, index >= opened)


func _build_nucleotide(copy: int, index: int) -> void:
	_built[copy][index] = 1
	_built_count += 1
	var helix := _daughters[copy]
	var strand: int = NEW_STRAND[copy]
	helix.set_half_visible(index, strand, true)
	helix.fly_in_half(index, strand, 0.3 / maxf(speed, 0.25))
	if copy == LAGGING_COPY and not _fragment_announced:
		_fragment_announced = true
		status_changed.emit("Am Folgestrang arbeitet die Polymerase rückwärts, von der Helikase weg. Sie setzt immer wieder neu an und baut kurze Stücke: die Okazaki-Fragmente.")
	if rng.randf() < error_rate:
		var correct := _sequence.complement_strand()[index] if strand == 1 else _sequence.base_at(index)
		_make_error(copy, index, strand, correct)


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
	status_changed.emit("Position %d, Kopie %d: Die Polymerase baut %s statt %s ein. Die Basen passen nicht, es entstehen keine Wasserstoffbrücken." % [index + 1, copy + 1, wrong, correct])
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


## Rückt Helikase, Polymerasen und Kopien passend zum Fortschritt: Direkt
## hinter der Helikase liegen die Stränge noch beieinander, weiter hinten
## sind die Kopien ganz getrennt.
func _update_fork() -> void:
	for copy in 2:
		var helix := _daughters[copy]
		var direction := 1.0 if copy == 0 else -1.0
		# Nach oben in der Welt, umgerechnet in das liegende Koordinatensystem der Helix.
		var up_local := helix.global_basis.inverse() * Vector3.UP
		for index in range(_settled, _opened):
			var apart := smoothstep(0.0, FORK_ZONE, _progress - index)
			helix.set_pair_offset(index, up_local * (direction * SEPARATION * apart))
	# Basenpaare, die ihren Endabstand erreicht haben, bleiben ab jetzt stehen.
	while _settled < _opened and _progress - _settled >= FORK_ZONE:
		_settled += 1

	var working := _progress < _pair_total
	_helicase.visible = working
	_helicase.position = Vector3(_x_of(minf(_progress, _pair_total - 1.0) + 0.5), 0.0, 0.0)

	# Die Polymerase am Leitstrang folgt der Helikase. Die am Folgestrang
	# sitzt dort, wo sie zuletzt gebaut hat.
	_place_polymerase(LEADING_COPY, _progress - LEADING_DELAY)
	_place_polymerase(LAGGING_COPY, _lagging_position())

	for copy in 2:
		var label := _strand_labels[copy]
		label.visible = _progress > FORK_ZONE
		var side := 1.0 if copy == 0 else -1.0
		label.position = Vector3(_x_of(0.0) + 3.2, side * (SEPARATION + 1.75), 0.0)

	for entry: Dictionary in _tracked_marks.duplicate():
		var mark: Variant = entry["mark"]
		if not is_instance_valid(mark):
			_tracked_marks.erase(entry)
			continue
		(mark as Node3D).position = _daughters[entry["copy"]].pair_node(entry["index"]).position


## Die Stelle, an der die Polymerase am Folgestrang gerade arbeitet, oder
## -1, wenn sie auf das nächste Fragment wartet.
func _lagging_position() -> float:
	var best := -1.0
	var best_age := 1.5
	for index in range(maxi(0, _opened - FRAGMENT_LENGTH * 3), mini(_opened + 1, _pair_total)):
		var age := _progress - _build_time(LAGGING_COPY, index)
		if age >= 0.0 and age < best_age:
			best_age = age
			best = index
	return best


func _place_polymerase(copy: int, index: float) -> void:
	var polymerase := _polymerases[copy]
	var active := index >= 0.0 and index <= _pair_total - 1 and _built_count < _pair_total * 2
	polymerase.visible = active
	if not active:
		return
	var nearest := clampi(roundi(index), 0, _pair_total - 1)
	var height := _daughters[copy].to_global(_daughters[copy].pair_node(nearest).position).y
	polymerase.position = Vector3(_x_of(index), height, 0.0)


func _finish() -> void:
	_done = true
	playing = false
	_helicase.visible = false
	for polymerase in _polymerases:
		polymerase.visible = false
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
	stats_changed.emit(_built_count, _errors, _repaired, _remaining.size())


func _add_helix(title: String, colors: Array[Color]) -> HelixBuilder:
	var helix := HelixBuilder.new()
	helix.name = title
	helix.backbone_colors = colors
	helix.show_letters = show_letters
	# Wie die Haupt-Helix liegt auch diese quer im Bild.
	helix.rotation_degrees = Vector3(0.0, 0.0, -90.0)
	add_child(helix)
	return helix


## Ein Enzym als durchscheinende Kugel mit Namensschild.
func _build_enzyme(title: String, color: Color, size: Vector3, label_height: float) -> Node3D:
	var enzyme := Node3D.new()
	enzyme.name = title
	add_child(enzyme)
	var body := Shapes.sphere(enzyme, Vector3.ZERO, Shapes.sphere_mesh(1.0, 32), Shapes.glass(color))
	body.scale = size
	Shapes.label(enzyme, Vector3(0.0, label_height, 0.0), title, color.lightened(0.5), 44, 0.005)
	return enzyme


func _x_of(index: float) -> float:
	return (index - (_pair_total - 1) * 0.5) * RISE
