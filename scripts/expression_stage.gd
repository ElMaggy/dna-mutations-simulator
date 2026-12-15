class_name ExpressionStage
extends Node3D
## Animation „Vom Gen zum Protein“.
##
## 1. Transkription: Die RNA-Polymerase fährt an der DNA entlang und baut
##    eine mRNA. Sie trägt dieselbe Folge wie der gezeigte Strang, nur mit
##    U statt T.
## 2. Translation: Das Ribosom liest die mRNA in Dreierschritten und hängt
##    für jedes Codon eine Aminosäure an die wachsende Kette.
##
## Die mRNA liegt unter der Helix, jede Base genau unter ihrer Vorlage.
## Die Aminosäuren liegen darunter, jede unter ihrem Codon.
##
## Unter der Polymerase öffnet sich die Helix zu einer Blase: Die
## Wasserstoffbrücken lösen sich, die Stränge weichen auseinander und
## schließen sich dahinter wieder.
##
## Vereinfacht: Die mRNA wird nicht weiterverarbeitet (kein Spleißen).

signal status_changed(text: String)
## Das Ribosom steht auf dem Codon mit dieser Nummer (0 = erstes gelesenes
## Codon). -1 heißt: gerade keines.
signal codon_reached(codon_index: int)
signal finished

enum Phase { IDLE, TRANSCRIPTION, HANDOVER, SCANNING, TRANSLATION, DONE }

const RISE := 0.34
## Höhe der mRNA und der Aminosäurekette unter der Helix.
const MRNA_Y := -3.3
const PROTEIN_Y := -4.9
## Was die Kamera zeigen muss: halbe Höhe und Mitte des ganzen Aufbaus.
const VIEW_HALF_HEIGHT := 3.8
const VIEW_CENTER_Y := -1.95
const RNA_BACKBONE_COLOR := Color(0.86, 0.62, 0.78)
## So viele Basenpaare vor und hinter der Polymerase sind geöffnet.
const BUBBLE := 5.0
const BASES_PER_SECOND := 10.0
const SCAN_BASES_PER_SECOND := 30.0
const CODONS_PER_SECOND := 1.4
const HANDOVER_SECONDS := 1.4

var phase: int = Phase.IDLE
var playing: bool = false
## Tempo als Faktor: 1 ist normal, 2 doppelt so schnell.
var speed: float = 1.0
var show_letters: bool = true:
	set(value):
		show_letters = value
		for label in _base_labels:
			label.visible = value

## Die Helix, an der die Polymerase entlangfährt. Sie gehört der Hauptszene.
var _helix: HelixBuilder
var _sequence: DnaSequence
var _translation: DnaSequence.TranslationResult
var _rna: String = ""
## Fortschritt der aktuellen Phase: Basen bei der Transkription und beim
## Suchen, Codons bei der Translation, Sekunden bei der Übergabe.
var _progress: float = 0.0
var _shown_bases: int = 0
var _shown_codons: int = 0
var _bases: Array[Node3D] = []
var _base_labels: Array[Label3D] = []
var _beads: Array[Node3D] = []
var _polymerase: Node3D
var _ribosome: Node3D
var _mrna_root: Node3D
var _protein_root: Node3D

var _nucleotide_meshes: Dictionary = {}
var _nucleotide_material: ShaderMaterial
var _bead_mesh: SphereMesh
var _bead_link_mesh: CylinderMesh
var _rna_backbone_material: StandardMaterial3D
var _bead_materials: Dictionary = {}


func _ready() -> void:
	_bead_mesh = Shapes.sphere_mesh(0.36, 24)
	_bead_link_mesh = Shapes.unit_cylinder(0.09)
	_rna_backbone_material = Shapes.solid(RNA_BACKBONE_COLOR)
	_nucleotide_material = MeshAssembler.material(0.2)
	for base: String in ["A", "U", "C", "G"]:
		_nucleotide_meshes[base] = _build_nucleotide_mesh(base)
	for property: int in CodonTable.PROPERTY_COLORS:
		_bead_materials[property] = Shapes.solid(CodonTable.PROPERTY_COLORS[property], 0.2)


func _process(delta: float) -> void:
	if playing:
		advance(delta)


## Bereitet die Animation für eine Sequenz vor. Sie startet erst mit play().
## helix ist die Doppelhelix dieser Sequenz. Ohne sie läuft die Animation
## genauso, nur öffnet sich dann nichts.
func setup(sequence: DnaSequence, helix: HelixBuilder = null) -> void:
	clear()
	_helix = helix
	_sequence = sequence.copy()
	_translation = _sequence.translate()
	_rna = _sequence.rna()

	_mrna_root = Node3D.new()
	_mrna_root.name = "mRNA"
	add_child(_mrna_root)
	_protein_root = Node3D.new()
	_protein_root.name = "Protein"
	add_child(_protein_root)
	for index in _rna.length():
		_bases.append(_build_base(index))

	_polymerase = _build_enzyme("RNA-Polymerase", Color(0.45, 0.95, 0.55), Vector3(1.5, 1.5, 1.5), 2.05)
	_polymerase.position = Vector3(x_of(0), 0.0, 0.0)
	_ribosome = _build_ribosome()
	_ribosome.visible = false

	phase = Phase.IDLE
	_progress = 0.0
	playing = false
	codon_reached.emit(-1)
	status_changed.emit("Bereit. Start schreibt das Gen in mRNA ab und baut daraus das Protein.")


func play() -> void:
	if _sequence == null:
		return
	if phase == Phase.DONE:
		setup(_sequence, _helix)
	if phase == Phase.IDLE:
		_enter_transcription()
	playing = true


func pause() -> void:
	playing = false


func restart() -> void:
	if _sequence != null:
		setup(_sequence, _helix)


func is_done() -> bool:
	return phase == Phase.DONE


## Entfernt alles, was die Animation aufgebaut hat.
func clear() -> void:
	playing = false
	_close_bubble()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_bases.clear()
	_base_labels.clear()
	_beads.clear()
	_shown_bases = 0
	_shown_codons = 0
	_polymerase = null
	_ribosome = null
	phase = Phase.IDLE


## Wo sich gerade etwas tut. Die Kamera fährt dieser Stelle hinterher.
func focus_x() -> float:
	if phase == Phase.TRANSCRIPTION and _polymerase != null:
		return _polymerase.position.x
	if _ribosome != null and _ribosome.visible:
		return _ribosome.position.x
	return x_of(0) if _rna.length() > 0 else 0.0


## Weltposition der Base mit dieser Nummer entlang der Helix.
func x_of(index: float) -> float:
	return (index - (_rna.length() - 1) * 0.5) * RISE


func shown_base_count() -> int:
	return _shown_bases


func bead_count() -> int:
	return _beads.size()


## Spielt die Animation um delta Sekunden weiter. Läuft auch ohne
## Bildschirm, das nutzen die Tests.
func advance(delta: float) -> void:
	match phase:
		Phase.TRANSCRIPTION:
			_advance_transcription(delta)
		Phase.HANDOVER:
			_progress += delta * speed
			if _progress >= HANDOVER_SECONDS:
				_enter_scanning()
		Phase.SCANNING:
			_advance_scanning(delta)
		Phase.TRANSLATION:
			_advance_translation(delta)


# ---------------------------------------------------------------------------
# Transkription
# ---------------------------------------------------------------------------

func _enter_transcription() -> void:
	phase = Phase.TRANSCRIPTION
	_progress = 0.0
	status_changed.emit(
		"Transkription: Die RNA-Polymerase liest die DNA und baut die mRNA. Statt Thymin (T) setzt sie Uracil (U) ein."
	)


func _advance_transcription(delta: float) -> void:
	_progress = minf(_progress + delta * speed * BASES_PER_SECOND, _rna.length())
	_polymerase.position.x = x_of(minf(_progress, _rna.length() - 1))
	_open_bubble(_progress)
	while _shown_bases < int(_progress):
		_reveal(_bases[_shown_bases])
		_shown_bases += 1
	if _shown_bases >= _rna.length():
		phase = Phase.HANDOVER
		_progress = 0.0
		_polymerase.visible = false
		_close_bubble()
		status_changed.emit(
			"Die mRNA ist fertig: %d Basen. In der Zelle verlässt sie jetzt den Zellkern und trifft auf ein Ribosom." % _rna.length()
		)


# ---------------------------------------------------------------------------
# Translation
# ---------------------------------------------------------------------------

func _enter_scanning() -> void:
	if _translation.start < 0:
		_finish("Auf der mRNA gibt es kein Start-Codon AUG. Das Ribosom findet keinen Anfang, es entsteht kein Protein.")
		return
	phase = Phase.SCANNING
	_progress = 0.0
	_ribosome.visible = true
	_ribosome.position = Vector3(x_of(0), MRNA_Y, 0.0)
	if _sequence.reading_start >= 0:
		status_changed.emit("Translation: Das ist ein Ausschnitt aus der Mitte des Gens. Das Ribosom liest hier ab der ersten Base weiter.")
	else:
		status_changed.emit("Translation: Das Ribosom wandert an der mRNA entlang und sucht das Start-Codon AUG.")


func _advance_scanning(delta: float) -> void:
	var target := _translation.start + 1.0
	_progress = minf(_progress + delta * speed * SCAN_BASES_PER_SECOND, target)
	_ribosome.position.x = x_of(_progress)
	if _progress >= target:
		phase = Phase.TRANSLATION
		_progress = 0.0


func _advance_translation(delta: float) -> void:
	_progress += delta * speed * CODONS_PER_SECOND
	while _shown_codons < int(_progress) + 1 and phase == Phase.TRANSLATION:
		_read_codon(_shown_codons)
		_shown_codons += 1


## Das Ribosom rückt auf ein Codon und hängt die passende Aminosäure an.
func _read_codon(codon_index: int) -> void:
	if codon_index >= _translation.codons.size():
		_finish(
			"Die mRNA endet ohne Stopp-Codon, weil hier nur ein Ausschnitt des Gens gezeigt wird. Bis hierher: %d Aminosäuren." % _beads.size()
		)
		return
	var first_base := _translation.start + codon_index * 3
	var center_x := x_of(first_base + 1)
	_ribosome.position.x = center_x
	codon_reached.emit(codon_index)
	var codon := _rna.substr(first_base, 3)
	var letter := CodonTable.amino_for(codon)
	if letter == CodonTable.STOP:
		Shapes.label(_protein_root, Vector3(center_x, PROTEIN_Y, 0.0), "Stopp", Color(1.0, 0.45, 0.45), 56)
		_finish(
			"Stopp-Codon %s: Das Ribosom löst sich von der mRNA. Das Protein ist fertig und hat %d Aminosäuren." % [codon, _beads.size()]
		)
		return
	_add_bead(center_x, letter)
	status_changed.emit("Codon %s steht für %s (Aminosäure %d, %s)." % [
		codon,
		CodonTable.full_name(letter),
		_sequence.first_codon_number + codon_index,
		CodonTable.property_name(letter),
	])


func _add_bead(center_x: float, letter: String) -> void:
	var bead := Node3D.new()
	bead.name = "Aminosaeure_%d" % (_beads.size() + 1)
	bead.set_meta("letter", letter)
	_protein_root.add_child(bead)
	var slot := Vector3(center_x, PROTEIN_Y, 0.0)
	Shapes.sphere(bead, Vector3.ZERO, _bead_mesh, _bead_materials[CodonTable.property_of(letter)])
	Shapes.label(bead, Vector3(0.0, -0.62, 0.0), CodonTable.short_name(letter), Color(0.95, 0.95, 1.0), 48)
	if not _beads.is_empty():
		# Die Peptidbindung zur vorherigen Aminosäure, drei Basen weiter links.
		Shapes.cylinder_between(bead, Vector3(-3.0 * RISE, 0.0, 0.0), Vector3.ZERO, _bead_link_mesh, _rna_backbone_material)
	_beads.append(bead)
	# Die Aminosäure kommt aus dem Ribosom und rutscht an ihren Platz.
	bead.position = Vector3(center_x, MRNA_Y - 0.7, 0.0)
	bead.scale = Vector3.ONE * 0.2
	var tween := bead.create_tween().set_parallel(true)
	tween.tween_property(bead, "position", slot, 0.3 / maxf(speed, 0.1)).set_trans(Tween.TRANS_SINE)
	tween.tween_property(bead, "scale", Vector3.ONE, 0.3 / maxf(speed, 0.1))


func _finish(text: String) -> void:
	phase = Phase.DONE
	playing = false
	if _ribosome != null:
		_ribosome.visible = false
	if _polymerase != null:
		_polymerase.visible = false
	codon_reached.emit(-1)
	status_changed.emit(text)
	finished.emit()


# ---------------------------------------------------------------------------
# Bausteine
# ---------------------------------------------------------------------------

## Eine Base der mRNA: ein Stück Rückgrat, die Base als Stab nach oben
## und ihr Buchstabe. Unsichtbar, bis die Polymerase sie gebaut hat.
func _build_base(index: int) -> Node3D:
	var base := _rna[index]
	var node := Node3D.new()
	node.name = "Base_%d" % (index + 1)
	node.position = Vector3(x_of(index), MRNA_Y, 0.0)
	node.visible = false
	_mrna_root.add_child(node)
	var body := MeshInstance3D.new()
	body.mesh = _nucleotide_meshes[base]
	body.material_override = _nucleotide_material
	node.add_child(body)
	var color: Color = HelixBuilder.BASE_COLORS[base]
	var label := Shapes.label(node, Vector3(0.0, 0.98, 0.0), base, color.lightened(0.45), 56, 0.0036)
	label.visible = show_letters
	_base_labels.append(label)
	return node


## Ein neues Nukleotid löst sich von der DNA und sinkt an seinen Platz.
func _reveal(node: Node3D) -> void:
	node.visible = true
	var target := node.position
	node.position = Vector3(target.x, -1.2, 0.0)
	node.scale = Vector3.ONE * 0.3
	var seconds := 0.35 / maxf(speed, 0.25)
	var tween := node.create_tween().set_parallel(true)
	tween.tween_property(node, "position", target, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector3.ONE, seconds)


## Ein Nukleotid der mRNA als ein Mesh: ein gerades Stück Rückgrat mit
## Zucker und Phosphat, darauf die Base als flache Scheibe nach oben.
func _build_nucleotide_mesh(base: String) -> ArrayMesh:
	var assembler := MeshAssembler.new()
	var sphere := Shapes.sphere_mesh(1.0, 14)
	var cylinder := Shapes.unit_cylinder(0.5, 12)
	var half := RISE * 0.5
	# Rückgrat: liegender Zylinder von der Mitte zum vorigen bis zur Mitte
	# zum nächsten Nukleotid.
	var backbone := Basis(Vector3(0.0, 0.0, 0.14), Vector3(RISE, 0.0, 0.0), Vector3(0.0, 0.14, 0.0))
	assembler.add_mesh(cylinder, Transform3D(backbone, Vector3.ZERO), RNA_BACKBONE_COLOR)
	for end: float in [-half, half]:
		assembler.add_mesh(sphere, Transform3D(Basis.from_scale(Vector3.ONE * 0.12), Vector3(end, 0.0, 0.0)), RNA_BACKBONE_COLOR.lightened(0.12))
	assembler.add_mesh(sphere, Transform3D(Basis.from_scale(Vector3.ONE * 0.11), Vector3.ZERO), RNA_BACKBONE_COLOR.darkened(0.2))
	# Purine sind länger als Pyrimidine, wie in der Doppelhelix.
	var length := 0.56 if base in ["A", "G"] else 0.42
	var plate := Basis(Vector3(0.18, 0.0, 0.0), Vector3(0.0, length, 0.0), Vector3(0.0, 0.0, 0.11))
	assembler.add_mesh(cylinder, Transform3D(plate, Vector3(0.0, 0.08 + length * 0.5, 0.0)), HelixBuilder.BASE_COLORS[base])
	return assembler.build()


## Öffnet die Helix rund um die Polymerase und schließt sie dahinter.
func _open_bubble(center: float) -> void:
	if _helix == null or _helix.pair_count() != _rna.length():
		return
	var first := maxi(0, int(center - BUBBLE) - 3)
	var last := mini(_helix.pair_count() - 1, int(center + BUBBLE) + 3)
	for index in range(first, last + 1):
		var distance := absf(index - center)
		_helix.set_opening(index, 1.0 - smoothstep(BUBBLE * 0.35, BUBBLE, distance))


func _close_bubble() -> void:
	if _helix == null or not is_instance_valid(_helix) or _helix.pair_count() != _rna.length():
		return
	for index in _helix.pair_count():
		_helix.set_opening(index, 0.0)


## Ein Enzym als durchscheinende Kugel mit Namensschild.
func _build_enzyme(title: String, color: Color, size: Vector3, label_height: float) -> Node3D:
	var enzyme := Node3D.new()
	enzyme.name = title
	add_child(enzyme)
	var body := Shapes.sphere(enzyme, Vector3.ZERO, Shapes.sphere_mesh(1.0, 32), Shapes.glass(color))
	body.scale = size
	Shapes.label(enzyme, Vector3(0.0, label_height, 0.0), title, color.lightened(0.5), 48, 0.005)
	return enzyme


## Das Ribosom: eine kleine Untereinheit über der mRNA, eine große
## darunter. Aus der großen kommt die Aminosäurekette.
func _build_ribosome() -> Node3D:
	var ribosome := Node3D.new()
	ribosome.name = "Ribosom"
	add_child(ribosome)
	var mesh := Shapes.sphere_mesh(1.0, 32)
	var small := Shapes.sphere(ribosome, Vector3(0.0, 0.55, 0.0), mesh, Shapes.glass(Color(0.55, 0.68, 1.0)))
	small.scale = Vector3(1.0, 0.5, 0.8)
	var large := Shapes.sphere(ribosome, Vector3(0.0, -0.6, 0.0), mesh, Shapes.glass(Color(0.75, 0.58, 1.0)))
	large.scale = Vector3(1.3, 0.85, 1.0)
	Shapes.label(ribosome, Vector3(0.0, 1.35, 0.0), "Ribosom", Color(0.88, 0.82, 1.0), 48, 0.005)
	return ribosome
