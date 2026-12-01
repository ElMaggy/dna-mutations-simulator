class_name HelixBuilder
extends Node3D
## Baut aus einer DNA-Sequenz eine 3D-Doppelhelix aus Kugeln und Zylindern.
##
## Die Helix wächst entlang der lokalen Y-Achse und ist um den Ursprung
## zentriert. Die Maße folgen echter B-DNA: Radius 1 nm, 0,34 nm Abstand
## und rund 34 Grad Drehung pro Basenpaar. Eine Einheit entspricht 1 nm.

const BASE_COLORS := {
	"A": Color(0.24, 0.81, 0.42),  # Adenin: grün
	"T": Color(0.90, 0.28, 0.30),  # Thymin: rot
	"C": Color(0.23, 0.51, 0.96),  # Cytosin: blau
	"G": Color(0.96, 0.77, 0.09),  # Guanin: gelb
	"U": Color(0.96, 0.52, 0.16),  # Uracil (nur in RNA): orange
}
const BACKBONE_COLOR := Color(0.62, 0.67, 0.78)
## Farbe für einen frisch gebauten Strang, zum Beispiel bei der Replikation.
const NEW_STRAND_COLOR := Color(0.35, 0.85, 0.80)
## Farben für Markierungen an der Helix.
const MARK_CHANGED := Color(1.0, 0.75, 0.2)
const MARK_REMOVED := Color(1.0, 0.3, 0.3)
const MARK_FIXED := Color(0.4, 1.0, 0.5)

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
## Pro Basenpaar: die zwei Sprossenhälften, die zwei Buchstaben und die
## zwei Rückgrat-Stücke zum vorherigen Basenpaar (leer beim ersten).
var _rungs: Array[Array] = []
var _letters: Array[Array] = []
var _links: Array[Array] = []
var _marks: Array[Node3D] = []
var _pair_count: int = 0
var _base_materials: Dictionary = {}
var _backbone_materials: Array[StandardMaterial3D] = []
var _sphere_mesh: SphereMesh
var _rung_mesh: CylinderMesh
var _backbone_mesh: CylinderMesh
var _mark_mesh: CylinderMesh


func _ready() -> void:
	_create_shared_resources()


## Entfernt die alte Helix und baut eine neue aus der Sequenz.
func build(sequence: DnaSequence) -> void:
	build_strands(sequence.bases, sequence.complement_strand())


## Baut die Helix aus zwei frei wählbaren Strängen. Normalerweise ist der
## zweite der Gegenstrang des ersten. Bei einem Kopierfehler darf eine
## Base abweichen, das ergibt ein falsch gepaartes Basenpaar.
func build_strands(first_strand: String, second_strand: String) -> void:
	if _sphere_mesh == null:
		_create_shared_resources()
	clear()
	_backbone_materials = [_make_material(backbone_colors[0], 0.0), _make_material(backbone_colors[1], 0.0)]
	_pair_count = first_strand.length()
	for index in _pair_count:
		var bases: Array[String] = [first_strand[index], second_strand[index]]
		var pair := Node3D.new()
		pair.name = "Basenpaar_%d" % (index + 1)
		pair.set_meta("index", index)
		pair.set_meta("base", bases[0])
		add_child(pair)
		_pairs.append(pair)

		var points: Array[Vector3] = [strand_position(index, 0), strand_position(index, 1)]
		var middle := (points[0] + points[1]) * 0.5

		# Die Sprosse: eine Hälfte pro Base, jede in ihrer Farbe.
		_rungs.append([
			_add_cylinder(pair, points[0], middle, _rung_mesh, _base_materials[bases[0]]),
			_add_cylinder(pair, middle, points[1], _rung_mesh, _base_materials[bases[1]]),
		])

		# Das Rückgrat: eine Kugel pro Strang und ein Stück zum Vorgänger.
		var links: Array = []
		for strand in 2:
			_add_sphere(pair, points[strand], _backbone_materials[strand])
			if index > 0:
				links.append(_add_cylinder(
					pair, strand_position(index - 1, strand), points[strand],
					_backbone_mesh, _backbone_materials[strand]
				))
		_links.append(links)

		_letters.append([_add_letter(pair, points[0], bases[0]), _add_letter(pair, points[1], bases[1])])


## Löscht alle Basenpaare und Markierungen.
func clear() -> void:
	clear_marks()
	for pair in _pairs:
		remove_child(pair)
		pair.queue_free()
	_pairs.clear()
	_rungs.clear()
	_letters.clear()
	_links.clear()
	_pair_count = 0


## Gesamtlänge der Helix entlang ihrer Achse.
func helix_length() -> float:
	return maxf(_pair_count - 1, 0) * rise


func pair_count() -> int:
	return _pair_count


## Der Knoten eines Basenpaars, zum Beispiel zum Hervorheben.
func pair_node(index: int) -> Node3D:
	return _pairs[index]


## Der Buchstabe an einem Strang eines Basenpaars. strand ist 0 oder 1.
func letter(index: int, strand: int) -> Label3D:
	return _letters[index][strand]


## Mittelpunkt eines Basenpaars auf der Achse, in lokalen Koordinaten.
func pair_center(index: int) -> Vector3:
	return Vector3(0.0, _height_of(index), 0.0)


## Position des Rückgrats für ein Basenpaar. strand ist 0 oder 1.
func strand_position(index: int, strand: int) -> Vector3:
	var angle := deg_to_rad(index * twist_degrees)
	if strand == 1:
		angle += deg_to_rad(strand_offset_degrees)
	# sin für X und cos für Z ergibt eine rechtsgängige Helix, wie bei B-DNA.
	return Vector3(sin(angle) * radius, _height_of(index), cos(angle) * radius)


## Blendet ein Basenpaar ein oder aus, samt Rückgrat-Stück zum Vorgänger.
func set_pair_visible(index: int, shown: bool) -> void:
	_pairs[index].visible = shown


## Blendet nur das Rückgrat-Stück zwischen einem Basenpaar und seinem
## Vorgänger ein oder aus.
func set_link_visible(index: int, shown: bool) -> void:
	for link: MeshInstance3D in _links[index]:
		link.visible = shown


## Tauscht die Base an einem Strang eines Basenpaars aus, ohne neu zu bauen.
func set_strand_base(index: int, strand: int, base: String) -> void:
	var rung: MeshInstance3D = _rungs[index][strand]
	rung.material_override = _base_materials[base]
	var label: Label3D = _letters[index][strand]
	label.text = base
	label.modulate = _letter_color(base)
	if strand == 0:
		_pairs[index].set_meta("base", base)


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
	return _add_mark(center_height, maxf(count * rise, 0.24), color, 0.2, pulse)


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
		var wide := Vector3(1.35, height, 1.35)
		var normal := Vector3(1.0, height, 1.0)
		var tween := mark.create_tween().set_loops(3)
		tween.tween_property(mark, "scale", wide, 0.25).set_trans(Tween.TRANS_SINE)
		tween.tween_property(mark, "scale", normal, 0.35).set_trans(Tween.TRANS_SINE)
	return mark


# ---------------------------------------------------------------------------
# Bausteine
# ---------------------------------------------------------------------------

func _height_of(index: int) -> float:
	return (index - (_pair_count - 1) * 0.5) * rise


func _create_shared_resources() -> void:
	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radius = 0.17
	_sphere_mesh.height = 0.34
	_sphere_mesh.radial_segments = 20
	_sphere_mesh.rings = 10

	_rung_mesh = CylinderMesh.new()
	_rung_mesh.top_radius = 0.075
	_rung_mesh.bottom_radius = 0.075
	_rung_mesh.height = 1.0
	_rung_mesh.radial_segments = 12
	_rung_mesh.rings = 1

	_backbone_mesh = CylinderMesh.new()
	_backbone_mesh.top_radius = 0.09
	_backbone_mesh.bottom_radius = 0.09
	_backbone_mesh.height = 1.0
	_backbone_mesh.radial_segments = 12
	_backbone_mesh.rings = 1

	# Hülle für Markierungen: ein offenes Rohr, etwas weiter als die Helix.
	_mark_mesh = CylinderMesh.new()
	_mark_mesh.top_radius = 1.42
	_mark_mesh.bottom_radius = 1.42
	_mark_mesh.height = 1.0
	_mark_mesh.radial_segments = 40
	_mark_mesh.rings = 1
	_mark_mesh.cap_top = false
	_mark_mesh.cap_bottom = false

	for base: String in BASE_COLORS:
		_base_materials[base] = _make_material(BASE_COLORS[base], 0.35)


func _make_material(color: Color, glow: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.4
	material.metallic = 0.1
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	return material


func _letter_color(base: String) -> Color:
	var color: Color = BASE_COLORS.get(base, Color.WHITE)
	return color.lightened(0.45)


func _add_sphere(parent: Node3D, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = _sphere_mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


## Legt einen Zylinder zwischen zwei Punkte. Das Mesh ist 1 hoch und wird
## entlang seiner Y-Achse auf die passende Länge gestreckt.
func _add_cylinder(parent: Node3D, from: Vector3, to: Vector3, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	var direction := to - from
	var length := direction.length()
	var y_axis := direction / length
	var helper := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.99 else Vector3.FORWARD
	var x_axis := helper.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis)
	instance.transform = Transform3D(Basis(x_axis, y_axis * length, z_axis), (from + to) * 0.5)
	parent.add_child(instance)
	return instance


func _add_letter(parent: Node3D, strand_point: Vector3, base: String) -> Label3D:
	var label := Label3D.new()
	label.text = base
	label.font_size = 64
	label.pixel_size = 0.004
	label.outline_size = 16
	label.modulate = _letter_color(base)
	label.outline_modulate = Color(0.02, 0.03, 0.06)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Etwas außerhalb des Rückgrats, damit der Buchstabe frei steht.
	var outward := Vector3(strand_point.x, 0.0, strand_point.z).normalized()
	label.position = strand_point + outward * 0.38
	label.visible = show_letters
	parent.add_child(label)
	return label
