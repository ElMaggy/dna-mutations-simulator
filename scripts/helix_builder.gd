class_name HelixBuilder
extends Node3D
## Baut aus einer DNA-Sequenz eine 3D-Doppelhelix.
##
## Jedes Basenpaar besteht aus zwei Hälften, einer pro Strang. Eine Hälfte
## ist ein Nukleotid: ein Stück geschwungenes Rückgrat mit Zucker und
## Phosphat und daran die Base als flache Scheibe. Die großen Basen A und G
## (Purine) sind länger als die kleinen T und C (Pyrimidine). Zwischen den
## Basen liegen die Wasserstoffbrücken: zwei bei A und T, drei bei G und C.
##
## Die Helix wächst entlang der lokalen Y-Achse und ist um den Ursprung
## zentriert. Die Maße folgen echter B-DNA: Radius 1 nm, 0,34 nm Abstand
## und rund 34 Grad Drehung pro Basenpaar. Eine Einheit entspricht 1 nm.
##
## Die Hälften lassen sich einzeln ein- und ausblenden und auseinanderziehen.
## Das nutzen die Animationen für Replikation und Transkription.

const BASE_COLORS := {
	"A": Color(0.24, 0.81, 0.42),  # Adenin: grün
	"T": Color(0.90, 0.28, 0.30),  # Thymin: rot
	"C": Color(0.23, 0.51, 0.96),  # Cytosin: blau
	"G": Color(0.96, 0.77, 0.09),  # Guanin: gelb
	"U": Color(0.96, 0.52, 0.16),  # Uracil (nur in RNA): orange
}
const BACKBONE_COLOR := Color(0.66, 0.71, 0.82)
## Farbe für einen frisch gebauten Strang, zum Beispiel bei der Replikation.
const NEW_STRAND_COLOR := Color(0.30, 0.86, 0.80)
const BOND_COLOR := Color(0.92, 0.95, 1.0)
## Farben für Markierungen an der Helix.
const MARK_CHANGED := Color(1.0, 0.75, 0.2)
const MARK_REMOVED := Color(1.0, 0.3, 0.3)
const MARK_FIXED := Color(0.4, 1.0, 0.5)

## Anteil an der Sprosse: Purine (A, G) sind größer als Pyrimidine (T, C).
const PURINE_SHARE := 0.56
const PYRIMIDINE_SHARE := 0.44
## Lücke zwischen den beiden Basen, überbrückt von den Wasserstoffbrücken.
const BOND_GAP := 0.13
const TUBE_RADIUS := 0.085
const PHOSPHATE_RADIUS := 0.135
const SUGAR_RADIUS := 0.115
const BASE_WIDTH := 0.30
const BASE_THICKNESS := 0.11
## So weit rücken die Hälften auseinander, wenn die Helix sich öffnet.
const OPENING_DISTANCE := 0.55

## Abstand der Rückgrat-Stränge von der Mittelachse.
@export var radius: float = 1.0
## Höhenunterschied zwischen zwei Basenpaaren.
@export var rise: float = 0.34
## Drehung pro Basenpaar in Grad (rund 10,5 Basenpaare pro Windung).
@export var twist_degrees: float = 34.3
## Winkel zwischen den beiden Strängen. Weniger als 180 Grad erzeugt die
## große und die kleine Furche, die echte DNA hat.
@export var strand_offset_degrees: float = 150.0
## Farben der beiden Rückgrat-Stränge. Vor dem Bauen setzen.
var backbone_colors: Array[Color] = [BACKBONE_COLOR, BACKBONE_COLOR]

## Buchstaben an den Basen ein- oder ausblenden.
var show_letters: bool = true:
	set(value):
		show_letters = value
		for pair_letters: Array in _letters:
			for label: Label3D in pair_letters:
				label.visible = value

var _pairs: Array[Node3D] = []
## Pro Basenpaar: die zwei Hälften, ihre Buchstaben, ihre Basen und die
## Wasserstoffbrücken.
var _halves: Array[Array] = []
var _letters: Array[Array] = []
var _bases: Array[Array] = []
var _bonds: Array[MeshInstance3D] = []
var _openings: PackedFloat32Array = PackedFloat32Array()
## Basenpaare, deren Wasserstoffbrücken auch mit nur einer Hälfte zu sehen sind.
var _forced_bonds: PackedByteArray = PackedByteArray()
var _offsets: PackedVector3Array = PackedVector3Array()
var _marks: Array[Node3D] = []
var _pair_count: int = 0
## Fertige Meshes, damit gleiche Nukleotide dieselbe Geometrie teilen.
var _mesh_cache: Dictionary = {}
var _material: ShaderMaterial
var _bond_material: ShaderMaterial
var _sphere_mesh: SphereMesh
var _plate_mesh: CylinderMesh
var _bond_mesh: CylinderMesh
var _mark_mesh: CylinderMesh


func _ready() -> void:
	_create_shared_resources()


## Entfernt die alte Helix und baut eine neue aus der Sequenz.
func build(sequence: DnaSequence) -> void:
	build_strands(sequence.bases, sequence.complement_strand())


## Baut die Helix aus zwei frei wählbaren Strängen. Normalerweise ist der
## zweite der Gegenstrang des ersten. Bei einem Kopierfehler darf eine
## Base abweichen, das ergibt ein falsch gepaartes Basenpaar ohne
## Wasserstoffbrücken.
func build_strands(first_strand: String, second_strand: String) -> void:
	if _sphere_mesh == null:
		_create_shared_resources()
	clear()
	_pair_count = first_strand.length()
	_openings.resize(_pair_count)
	_openings.fill(0.0)
	_forced_bonds.resize(_pair_count)
	_forced_bonds.fill(0)
	_offsets.resize(_pair_count)
	_offsets.fill(Vector3.ZERO)
	for index in _pair_count:
		var bases: Array[String] = [first_strand[index], second_strand[index]]
		var pair := Node3D.new()
		pair.name = "Basenpaar_%d" % (index + 1)
		pair.set_meta("index", index)
		pair.set_meta("base", bases[0])
		# Jedes Basenpaar ist gegenüber dem vorigen gedreht und verschoben.
		# Dadurch teilen sich alle Paare dieselben Meshes.
		pair.transform = _pair_transform(index)
		add_child(pair)
		_pairs.append(pair)
		_bases.append(bases)

		var halves: Array = []
		var letters: Array = []
		for strand in 2:
			var half := MeshInstance3D.new()
			half.name = "Strang_%d" % (strand + 1)
			half.material_override = _material
			half.mesh = _half_mesh(strand, bases[strand], bases[1 - strand])
			pair.add_child(half)
			halves.append(half)
			letters.append(_add_letter(half, strand, bases[strand]))
		_halves.append(halves)
		_letters.append(letters)

		var bonds := MeshInstance3D.new()
		bonds.name = "Wasserstoffbruecken"
		bonds.material_override = _bond_material
		pair.add_child(bonds)
		_bonds.append(bonds)
		_refresh_bonds(index)


## Löscht alle Basenpaare und Markierungen.
func clear() -> void:
	clear_marks()
	for pair in _pairs:
		remove_child(pair)
		pair.queue_free()
	_pairs.clear()
	_halves.clear()
	_letters.clear()
	_bases.clear()
	_bonds.clear()
	_pair_count = 0


## Gesamtlänge der Helix entlang ihrer Achse.
func helix_length() -> float:
	return maxf(_pair_count - 1, 0) * rise


func pair_count() -> int:
	return _pair_count


## Der Knoten eines Basenpaars. Er sitzt auf der Achse der Helix.
func pair_node(index: int) -> Node3D:
	return _pairs[index]


## Eine Hälfte eines Basenpaars: das Nukleotid an Strang 0 oder 1.
func half_node(index: int, strand: int) -> MeshInstance3D:
	return _halves[index][strand]


## Der Buchstabe an einem Strang eines Basenpaars. strand ist 0 oder 1.
func letter(index: int, strand: int) -> Label3D:
	return _letters[index][strand]


## Die Base, die gerade an einem Strang eines Basenpaars sitzt.
func base_at(index: int, strand: int) -> String:
	return _bases[index][strand]


## Mittelpunkt eines Basenpaars auf der Achse, in lokalen Koordinaten und
## ohne die Verschiebung aus set_pair_offset().
func pair_center(index: int) -> Vector3:
	return Vector3(0.0, _height_of(index), 0.0)


## Position des Zuckers am Rückgrat für ein Basenpaar. strand ist 0 oder 1.
func strand_position(index: int, strand: int) -> Vector3:
	var angle := deg_to_rad(index * twist_degrees)
	if strand == 1:
		angle += deg_to_rad(strand_offset_degrees)
	# sin für X und cos für Z ergibt eine rechtsgängige Helix, wie bei B-DNA.
	return Vector3(sin(angle) * radius, _height_of(index), cos(angle) * radius)


## Blendet ein ganzes Basenpaar ein oder aus.
func set_pair_visible(index: int, shown: bool) -> void:
	_pairs[index].visible = shown


## Blendet eine Hälfte eines Basenpaars ein oder aus. Die
## Wasserstoffbrücken gibt es nur, wenn beide Hälften zu sehen sind.
func set_half_visible(index: int, strand: int, shown: bool) -> void:
	(_halves[index][strand] as MeshInstance3D).visible = shown
	_refresh_bonds(index)


## Zeigt die Wasserstoffbrücken eines Paars auch dann, wenn nur eine
## Hälfte zu sehen ist. Nötig, wenn die andere Hälfte von einer zweiten
## Helix an derselben Stelle gezeichnet wird.
func set_bonds_forced(index: int, forced: bool) -> void:
	if (_forced_bonds[index] == 1) == forced:
		return
	_forced_bonds[index] = 1 if forced else 0
	_refresh_bonds(index)


func is_half_visible(index: int, strand: int) -> bool:
	return (_halves[index][strand] as MeshInstance3D).visible


## Verschiebt ein Basenpaar aus der Achse heraus, in lokalen Koordinaten.
## Die Replikation zieht so die beiden Kopien auseinander.
func set_pair_offset(index: int, offset: Vector3) -> void:
	_offsets[index] = offset
	_pairs[index].position = pair_center(index) + offset


func pair_offset(index: int) -> Vector3:
	return _offsets[index]


## Öffnet ein Basenpaar: Bei 0 liegen die Hälften aneinander, bei 1 sind
## sie auseinandergezogen und die Wasserstoffbrücken gelöst.
func set_opening(index: int, amount: float) -> void:
	amount = clampf(amount, 0.0, 1.0)
	if is_equal_approx(_openings[index], amount):
		return
	_openings[index] = amount
	for strand in 2:
		(_halves[index][strand] as MeshInstance3D).position = _strand_direction(strand) * amount * OPENING_DISTANCE
	_refresh_bonds(index)


func opening(index: int) -> float:
	return _openings[index]


## Tauscht die Base an einem Strang eines Basenpaars aus, ohne neu zu bauen.
func set_strand_base(index: int, strand: int, base: String) -> void:
	_bases[index][strand] = base
	# Auch die Partnerbase ändert ihre Länge, wenn der Partner größer oder
	# kleiner wird.
	for half_strand in 2:
		var half: MeshInstance3D = _halves[index][half_strand]
		half.mesh = _half_mesh(half_strand, _bases[index][half_strand], _bases[index][1 - half_strand])
	var label: Label3D = _letters[index][strand]
	label.text = base
	label.modulate = _letter_color(base)
	if strand == 0:
		_pairs[index].set_meta("base", base)
	_refresh_bonds(index)


## true, wenn die beiden Basen eines Paars zueinander passen.
func is_matched(index: int) -> bool:
	return DnaSequence.complement_of(_bases[index][0]) == _bases[index][1]


## true, wenn die Wasserstoffbrücken eines Paars gerade zu sehen sind.
func has_bonds(index: int) -> bool:
	return _bonds[index].visible


# ---------------------------------------------------------------------------
# Kleine Animationen
# ---------------------------------------------------------------------------

## Lässt Basenpaare kurz anschwellen, damit eine Änderung ins Auge fällt.
func pop_pairs(start: int, count: int) -> void:
	for index in range(maxi(start, 0), mini(start + count, _pair_count)):
		var pair := _pairs[index]
		pair.scale = Vector3.ONE * 0.2
		var tween := pair.create_tween()
		tween.tween_property(pair, "scale", Vector3.ONE * 1.35, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(pair, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_SINE)


## Lässt eine Hälfte von außen an ihren Platz fliegen, wie ein Nukleotid,
## das gerade eingebaut wird.
func fly_in_half(index: int, strand: int, seconds: float = 0.35) -> void:
	var half: MeshInstance3D = _halves[index][strand]
	var target := _strand_direction(strand) * _openings[index] * OPENING_DISTANCE
	half.position = target + _strand_direction(strand) * 1.6
	half.scale = Vector3.ONE * 0.3
	var tween := half.create_tween().set_parallel(true)
	tween.tween_property(half, "position", target, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(half, "scale", Vector3.ONE, seconds).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ---------------------------------------------------------------------------
# Markierungen
# ---------------------------------------------------------------------------

## Legt eine leuchtende Hülle um count Basenpaare ab start. Mit pulse
## pocht sie kurz, damit das Auge die Stelle findet.
func mark_range(start: int, count: int, color: Color = MARK_CHANGED, pulse: bool = true) -> Node3D:
	if _pair_count == 0 or count <= 0:
		return null
	start = clampi(start, 0, _pair_count - 1)
	count = mini(count, _pair_count - start)
	var center_height := (_height_of(start) + _height_of(start + count - 1)) * 0.5
	return _add_mark(center_height, maxf(count * rise, 0.24), color, 0.16, pulse)


## Markiert die Nahtstelle vor dem Basenpaar index mit einer dünnen
## Scheibe. Dort ist etwas herausgefallen.
func mark_gap(index: int, color: Color = MARK_REMOVED, pulse: bool = true) -> Node3D:
	if _pair_count == 0:
		return null
	var height := _height_of(clampi(index, 0, _pair_count)) - rise * 0.5
	return _add_mark(height, 0.07, color, 0.55, pulse)


func clear_marks() -> void:
	for mark in _marks:
		if is_instance_valid(mark):
			mark.queue_free()
	_marks.clear()


## Entfernt eine einzelne Markierung.
func remove_mark(mark: Node3D) -> void:
	_marks.erase(mark)
	if is_instance_valid(mark):
		mark.queue_free()


func mark_count() -> int:
	return _marks.size()


func _add_mark(center_height: float, height: float, color: Color, alpha: float, pulse: bool) -> Node3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	var mark := MeshInstance3D.new()
	mark.name = "Markierung"
	mark.mesh = _mark_mesh
	mark.material_override = material
	mark.position = Vector3(0.0, center_height, 0.0)
	mark.scale = Vector3(1.0, height, 1.0)
	add_child(mark)
	_marks.append(mark)
	if pulse:
		var wide := Vector3(1.3, height, 1.3)
		var normal := Vector3(1.0, height, 1.0)
		var tween := mark.create_tween().set_loops(3)
		tween.tween_property(mark, "scale", wide, 0.25).set_trans(Tween.TRANS_SINE)
		tween.tween_property(mark, "scale", normal, 0.35).set_trans(Tween.TRANS_SINE)
	return mark


# ---------------------------------------------------------------------------
# Geometrie
# ---------------------------------------------------------------------------

func _height_of(index: int) -> float:
	return (index - (_pair_count - 1) * 0.5) * rise


func _pair_transform(index: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(index * twist_degrees)), pair_center(index))


## Richtung von der Achse zum Rückgrat eines Strangs, im Koordinatensystem
## eines Basenpaars. Strang 0 liegt dort immer bei Winkel 0.
func _strand_direction(strand: int) -> Vector3:
	var angle := deg_to_rad(strand_offset_degrees) if strand == 1 else 0.0
	return Vector3(sin(angle), 0.0, cos(angle))


func _share_of(base: String) -> float:
	return PURINE_SHARE if base in ["A", "G"] else PYRIMIDINE_SHARE


## Wo die Sprosse zwischen den beiden Basen geteilt ist: Anteil der Base
## von Strang 0 an der ganzen Strecke.
func _split_of(first_base: String, second_base: String) -> float:
	var first := _share_of(first_base)
	return first / (first + _share_of(second_base))


## Das Mesh eines Nukleotids: Rückgrat, Phosphate, Zucker und Base.
func _half_mesh(strand: int, base: String, partner: String) -> ArrayMesh:
	var color := backbone_colors[strand]
	var split := _split_of(base, partner) if strand == 0 else 1.0 - _split_of(partner, base)
	var key := "%d|%s|%.3f|%s" % [strand, base, split, color.to_html()]
	if _mesh_cache.has(key):
		return _mesh_cache[key]

	var assembler := MeshAssembler.new()
	var start_angle := deg_to_rad(strand_offset_degrees) if strand == 1 else 0.0
	var twist := deg_to_rad(twist_degrees)

	# Das Rückgrat folgt der Schraubenlinie von der Mitte zum vorigen
	# Basenpaar bis zur Mitte zum nächsten.
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var binormals := PackedVector3Array()
	var steps := 6
	for step in steps + 1:
		var t := float(step) / steps - 0.5
		var angle := start_angle + t * twist
		var outward := Vector3(sin(angle), 0.0, cos(angle))
		var tangent := Vector3(cos(angle) * radius * twist, rise, -sin(angle) * radius * twist).normalized()
		points.append(outward * radius + Vector3(0.0, t * rise, 0.0))
		normals.append(outward)
		binormals.append(tangent.cross(outward).normalized())
	assembler.add_tube(points, normals, binormals, TUBE_RADIUS, 10, color)

	# Phosphat an beiden Enden: Es verbindet dieses Nukleotid mit den Nachbarn.
	for end: int in [0, steps]:
		assembler.add_mesh(_sphere_mesh, Transform3D(Basis.from_scale(Vector3.ONE * PHOSPHATE_RADIUS), points[end]), color.lightened(0.12))
	# Zucker in der Mitte: Daran hängt die Base.
	var sugar := _strand_direction(strand) * radius
	assembler.add_mesh(_sphere_mesh, Transform3D(Basis.from_scale(Vector3.ONE * SUGAR_RADIUS), sugar), color.darkened(0.22))

	# Die Base als flache Scheibe vom Zucker bis kurz vor die Mitte der Sprosse.
	var other_sugar := _strand_direction(1 - strand) * radius
	var first_sugar := _strand_direction(0) * radius
	var second_sugar := _strand_direction(1) * radius
	var rung := second_sugar - first_sugar
	var meeting := first_sugar + rung * (split if strand == 0 else 1.0 - split)
	var toward := (other_sugar - sugar).normalized()
	var from := sugar + toward * SUGAR_RADIUS * 0.6
	var to := meeting - toward * BOND_GAP * 0.5
	var along := to - from
	var side := toward.cross(Vector3.UP).normalized()
	var plate_basis := Basis(side * BASE_WIDTH, along, Vector3.UP * BASE_THICKNESS)
	assembler.add_mesh(_plate_mesh, Transform3D(plate_basis, (from + to) * 0.5), BASE_COLORS.get(base, Color.WHITE))

	var mesh := assembler.build()
	_mesh_cache[key] = mesh
	return mesh


## Das Mesh der Wasserstoffbrücken eines Paars: zwei oder drei dünne
## Stäbe über die Lücke zwischen den Basen.
func _bond_mesh_for(first_base: String, second_base: String) -> ArrayMesh:
	var count := 3 if first_base in ["G", "C"] else 2
	var split := _split_of(first_base, second_base)
	var key := "bonds|%d|%.3f" % [count, split]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var assembler := MeshAssembler.new()
	var first_sugar := _strand_direction(0) * radius
	var rung := _strand_direction(1) * radius - first_sugar
	var toward := rung.normalized()
	var side := toward.cross(Vector3.UP).normalized()
	var meeting := first_sugar + rung * split
	var length := BOND_GAP + 0.04
	for bond in count:
		var shift := (bond - (count - 1) * 0.5) * 0.095
		var bond_basis := Basis(side * 1.0, toward * length, Vector3.UP * 1.0)
		assembler.add_mesh(_bond_mesh, Transform3D(bond_basis, meeting + side * shift), BOND_COLOR)
	var mesh := assembler.build()
	_mesh_cache[key] = mesh
	return mesh


## Zeigt die Wasserstoffbrücken nur, wenn beide Hälften da sind, die Basen
## zueinander passen und das Paar geschlossen ist.
func _refresh_bonds(index: int) -> void:
	var bonds := _bonds[index]
	var both_halves := is_half_visible(index, 0) and is_half_visible(index, 1)
	var shown := (
		is_matched(index)
		and (both_halves or _forced_bonds[index] == 1)
		and _openings[index] < 0.05
	)
	bonds.visible = shown
	if shown:
		bonds.mesh = _bond_mesh_for(_bases[index][0], _bases[index][1])


func _create_shared_resources() -> void:
	_material = MeshAssembler.material(0.2)
	_bond_material = MeshAssembler.material(0.6)

	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radius = 1.0
	_sphere_mesh.height = 2.0
	_sphere_mesh.radial_segments = 14
	_sphere_mesh.rings = 7

	# Zylinder mit Durchmesser 1 und Höhe 1. Gestreckt ergibt er die flache,
	# abgerundete Scheibe einer Base.
	_plate_mesh = CylinderMesh.new()
	_plate_mesh.top_radius = 0.5
	_plate_mesh.bottom_radius = 0.5
	_plate_mesh.height = 1.0
	_plate_mesh.radial_segments = 14
	_plate_mesh.rings = 1

	_bond_mesh = CylinderMesh.new()
	_bond_mesh.top_radius = 0.022
	_bond_mesh.bottom_radius = 0.022
	_bond_mesh.height = 1.0
	_bond_mesh.radial_segments = 6
	_bond_mesh.rings = 1

	# Hülle für Markierungen: ein offenes Rohr, etwas weiter als die Helix.
	_mark_mesh = CylinderMesh.new()
	_mark_mesh.top_radius = 1.5
	_mark_mesh.bottom_radius = 1.5
	_mark_mesh.height = 1.0
	_mark_mesh.radial_segments = 40
	_mark_mesh.rings = 1
	_mark_mesh.cap_top = false
	_mark_mesh.cap_bottom = false


func _letter_color(base: String) -> Color:
	var color: Color = BASE_COLORS.get(base, Color.WHITE)
	return color.lightened(0.45)


func _add_letter(half: MeshInstance3D, strand: int, base: String) -> Label3D:
	var label := Label3D.new()
	label.text = base
	label.font_size = 56
	label.pixel_size = 0.0036
	label.outline_size = 14
	label.modulate = _letter_color(base)
	label.outline_modulate = Color(0.02, 0.03, 0.06)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Etwas außerhalb des Rückgrats, damit der Buchstabe frei steht. Er hängt
	# an seiner Hälfte und wandert mit ihr.
	label.position = _strand_direction(strand) * (radius + 0.40)
	label.visible = show_letters
	half.add_child(label)
	return label
