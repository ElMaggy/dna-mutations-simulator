extends Node3D
## Hauptszene: lädt den Katalog, hält die aktuelle Sequenz und verbindet
## die Bedienoberfläche mit der 3D-Ansicht und den beiden Animationen.

const SEQUENCES_PATH := "res://data/sequences.json"
const SETTINGS_PATH := "user://einstellungen.cfg"
const ROTATION_SPEED := 0.35
## Bei dieser Fenstergröße hat die Oberfläche den Maßstab 1.
const BASE_HEIGHT := 800.0
const BASE_WIDTH := 1000.0
## Länger darf eine Sequenz durch Einfügen und Verdoppeln nicht werden.
const MAX_LENGTH := 600
const MIN_LENGTH := 9

@onready var helix: HelixBuilder = $Helix
@onready var camera_rig: OrbitCamera = $KameraDrehpunkt
@onready var ui: SimulatorUI = $Oberflaeche
@onready var expression: ExpressionStage = $GenZuProtein
@onready var replication: ReplicationStage = $Replikation

## Alle Einträge des Katalogs. Jeder hat "name", "description", "gene",
## "sequence" (DnaSequence) und "disease" (leer, wenn es keine gibt).
var examples: Array[Dictionary] = []
var example_index: int = 0
## Die Sequenz des Eintrags, wie sie geladen wurde.
var original: DnaSequence
## Die Sequenz nach allen bisherigen Mutationen.
var sequence: DnaSequence
## Alle angewendeten Mutationen, die neueste zuletzt.
var history: Array[Mutator.Mutation] = []
var mode: int = SimulatorUI.Mode.MUTATION
var auto_rotate: bool = true
var show_letters: bool = true
## Vom Nutzer gewählte Größe der Oberfläche, 1.0 = 100 %.
var ui_scale: float = 1.0
var rng := RandomNumberGenerator.new()

var _fullscreen_busy: bool = false
## true, wenn die einzige Mutation die Krankheits-Mutation des Eintrags ist.
var _disease_shown: bool = false


func _ready() -> void:
	rng.randomize()
	get_window().min_size = Vector2i(480, 360)
	ui_scale = _load_ui_scale()
	get_window().size_changed.connect(_update_content_scale)
	_update_content_scale()

	examples = _load_examples()
	var names := PackedStringArray()
	for example in examples:
		names.append(example["name"])
	ui.set_examples(names)
	ui.set_ui_scale(ui_scale)
	_connect_ui()
	_connect_stages()
	ui.set_fullscreen_state(is_fullscreen())
	show_example(0)


func _connect_ui() -> void:
	ui.example_selected.connect(show_example)
	ui.mode_selected.connect(set_mode)
	ui.auto_rotate_toggled.connect(func(enabled: bool) -> void: auto_rotate = enabled)
	ui.letters_toggled.connect(set_show_letters)
	ui.ui_scale_changed.connect(set_ui_scale)
	ui.layout_changed.connect(_on_layout_changed)
	ui.fullscreen_requested.connect(toggle_fullscreen)
	ui.disease_requested.connect(trigger_disease)
	ui.mutation_requested.connect(request_mutation)
	ui.undo_requested.connect(undo)
	ui.reset_requested.connect(reset_sequence)
	ui.play_requested.connect(toggle_play)
	ui.restart_requested.connect(restart_animation)
	ui.speed_changed.connect(func(value: float) -> void:
		expression.speed = value
		replication.speed = value
	)
	ui.error_rate_changed.connect(func(value: float) -> void: replication.error_rate = value)
	ui.proofreading_toggled.connect(func(enabled: bool) -> void: replication.proofreading = enabled)
	ui.adopt_errors_requested.connect(adopt_replication_errors)


func _connect_stages() -> void:
	expression.status_changed.connect(_on_stage_status)
	expression.codon_reached.connect(ui.highlight_codon)
	expression.finished.connect(func() -> void: ui.set_playing(false, true))
	replication.status_changed.connect(_on_stage_status)
	replication.stats_changed.connect(ui.set_stats)
	replication.finished.connect(func(errors: Array) -> void:
		ui.set_playing(false, true)
		ui.set_adopt_visible(not errors.is_empty())
		# Zum Schluss beide Kopien ganz zeigen.
		if camera_rig.following:
			camera_rig.pan_to(0.0, 1.0)
	)


func _process(delta: float) -> void:
	if auto_rotate and helix.visible:
		# Die Helix liegt quer im Bild und dreht sich um ihre eigene Achse.
		helix.rotate_object_local(Vector3.UP, delta * ROTATION_SPEED)
	# Die Kamera begleitet eine laufende Animation.
	if mode == SimulatorUI.Mode.EXPRESSION and expression.playing:
		camera_rig.follow(expression.focus_x(), delta)
	elif mode == SimulatorUI.Mode.REPLICATION and replication.playing:
		camera_rig.follow(replication.focus_x(), delta)


## _input statt _unhandled_input: So kommt F11 auch an, wenn gerade ein
## Regler oder eine Auswahlliste den Tastaturfokus hat.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var alt_enter: bool = event.alt_pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]
	if event.keycode == KEY_F11 or alt_enter:
		toggle_fullscreen()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and is_fullscreen():
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Sequenz und Mutationen
# ---------------------------------------------------------------------------

## Lädt einen Eintrag des Katalogs als gesunde Ausgangssequenz.
func show_example(index: int) -> void:
	example_index = index
	var example := examples[index]
	original = (example["sequence"] as DnaSequence).copy()
	sequence = original.copy()
	history.clear()
	_disease_shown = false
	ui.select_example(index)
	ui.show_entry(_entry_description(), not (example["disease"] as Dictionary).is_empty())
	_rebuild(true)


## Wendet die echte Mutation der gewählten Krankheit auf die gesunde
## Sequenz an.
func trigger_disease() -> void:
	var disease: Dictionary = examples[example_index]["disease"]
	if disease.is_empty():
		return
	var mutation := Mutator.from_dictionary(original, disease["mutation"])
	if mutation == null:
		ui.show_notice("Die Mutation dieses Eintrags passt nicht zur Sequenz.")
		return
	history.clear()
	sequence = original.copy()
	apply_mutation(mutation)
	_disease_shown = true
	_show_mutation_result()


## Erzeugt eine zufällige Mutation. action ist ein Schlüssel aus
## SimulatorUI.POINT_ACTIONS oder SEGMENT_ACTIONS.
func request_mutation(action: String) -> void:
	var grows := action in ["insert", "duplicate"]
	var shrinks := action in ["delete", "segment_delete"]
	if grows and sequence.length() >= MAX_LENGTH:
		ui.show_notice("Die Sequenz ist schon sehr lang. Setze sie zurück, bevor du weitere Basen einfügst.")
		return
	if shrinks and sequence.length() <= MIN_LENGTH:
		ui.show_notice("Die Sequenz ist zu kurz, um noch mehr zu löschen.")
		return
	var mutation: Mutator.Mutation
	match action:
		"swap":
			mutation = Mutator.random_substitution(sequence, rng, true)
		"insert":
			mutation = Mutator.random_insertion(sequence, rng, true)
		"delete":
			mutation = Mutator.random_deletion(sequence, rng, true)
		"duplicate":
			mutation = Mutator.random_segment_mutation(sequence, Mutator.Kind.DUPLICATION, rng)
		"invert":
			mutation = Mutator.random_segment_mutation(sequence, Mutator.Kind.INVERSION, rng)
		"segment_delete":
			mutation = Mutator.random_segment_mutation(sequence, Mutator.Kind.DELETION, rng)
		_:
			return
	apply_mutation(mutation)


## Übernimmt eine Mutation: neue Sequenz, neue Helix, Markierung, Texte.
func apply_mutation(mutation: Mutator.Mutation) -> void:
	history.append(mutation)
	sequence = mutation.after.copy()
	_disease_shown = false
	_rebuild(false)


## Nimmt die letzte Mutation zurück.
func undo() -> void:
	if history.is_empty():
		return
	var undone: Mutator.Mutation = history.pop_back()
	sequence = undone.before.copy()
	_disease_shown = false
	_rebuild(false)


## Zurück zur Ausgangssequenz des Eintrags.
func reset_sequence() -> void:
	history.clear()
	sequence = original.copy()
	_disease_shown = false
	_rebuild(false)


## Baut die Anzeige nach einer Änderung der Sequenz neu auf. Mit reframe
## stellt sich auch die Kamera neu ein, etwa nach dem Laden eines Eintrags.
func _rebuild(reframe: bool) -> void:
	helix.show_letters = show_letters
	helix.build(sequence)
	ui.set_history_size(history.size())
	if mode == SimulatorUI.Mode.MUTATION:
		_frame_camera(reframe)
		_mark_last_mutation()
		_show_mutation_result()
	else:
		# In den Animationen beginnt mit jeder neuen Sequenz alles von vorn.
		_enter_mode(true)


## Markiert an der Helix, was die letzte Mutation verändert hat, und fährt
## mit der Kamera dorthin.
func _mark_last_mutation() -> void:
	helix.clear_marks()
	if history.is_empty():
		return
	var last: Mutator.Mutation = history.back()
	var center_index := last.highlight_start
	if last.highlight_length > 0:
		helix.mark_range(last.highlight_start, last.highlight_length, HelixBuilder.MARK_CHANGED)
		helix.pop_pairs(last.highlight_start, last.highlight_length)
		center_index += last.highlight_length / 2
	else:
		helix.mark_gap(last.highlight_start)
	center_index = clampi(center_index, 0, helix.pair_count() - 1)
	camera_rig.pan_to(helix.to_global(helix.pair_center(center_index)).x)


## Füllt die untere Leiste in der Ansicht „Mutation“.
func _show_mutation_result() -> void:
	var example := examples[example_index]
	var marked: Array[int] = []
	if history.is_empty():
		var small := _sequence_summary()
		if not (example["disease"] as Dictionary).is_empty():
			small += " Das ist die gesunde Sequenz. „Krankheit auslösen“ zeigt, was bei der Krankheit anders ist."
		ui.show_result(example["name"], _entry_description(), small)
	else:
		var last: Mutator.Mutation = history.back()
		for offset in last.highlight_length:
			marked.append(last.highlight_start + offset)
		var title := "%s: %s" % [Mutator.kind_name(last.kind), Mutator.effect_name(last.effect)]
		var text := "%s. %s" % [last.describe(), Mutator.protein_change_text(last.before, last.after)]
		if history.size() > 1:
			text += " Das war Mutation %d seit der Ausgangssequenz." % history.size()
		var small := Mutator.cause_text(last)
		if _disease_shown:
			var disease: Dictionary = example["disease"]
			title = "%s: %s" % [example["name"], Mutator.effect_name(last.effect)]
			small = "%s %s" % [disease.get("folge", ""), disease.get("vererbung", "")]
		ui.show_result(title, text, small)
	ui.show_sequences(original, sequence, marked)


## Gen und Beschreibung des gewählten Eintrags in einem Satz.
func _entry_description() -> String:
	var example := examples[example_index]
	var gene: String = example["gene"]
	var description: String = example["description"]
	return description if gene.is_empty() else "%s. %s" % [gene, description]


## Eine Zeile mit Länge und Protein der aktuellen Sequenz.
func _sequence_summary() -> String:
	var translation := sequence.translate()
	var parts := PackedStringArray(["%d Basenpaare" % sequence.length()])
	if translation.start < 0:
		parts.append("kein Start-Codon (ATG), es entsteht kein Protein")
	else:
		parts.append("%d Aminosäuren" % translation.amino.length())
		parts.append("endet mit Stopp-Codon" if translation.stopped else "kein Stopp-Codon im Ausschnitt")
	return ", ".join(parts) + "."


# ---------------------------------------------------------------------------
# Ansichten
# ---------------------------------------------------------------------------

## Wechselt zwischen „Mutation“, „Gen zu Protein“ und „Replikation“.
func set_mode(new_mode: int) -> void:
	if new_mode == mode:
		return
	mode = new_mode
	ui.set_mode(mode)
	_enter_mode(true)


## Richtet die Bühne für die aktuelle Ansicht ein.
func _enter_mode(reframe: bool) -> void:
	expression.clear()
	replication.clear()
	ui.set_playing(false)
	ui.set_adopt_visible(false)
	ui.highlight_codon(-1)
	helix.visible = mode != SimulatorUI.Mode.REPLICATION
	match mode:
		SimulatorUI.Mode.MUTATION:
			_frame_camera(reframe)
			_mark_last_mutation()
			_show_mutation_result()
		SimulatorUI.Mode.EXPRESSION:
			helix.clear_marks()
			ui.show_sequences(sequence, sequence)
			expression.show_letters = show_letters
			expression.setup(sequence, helix)
			_frame_camera(reframe)
		SimulatorUI.Mode.REPLICATION:
			ui.show_sequences(sequence, sequence)
			replication.show_letters = show_letters
			replication.setup(sequence)
			_frame_camera(reframe)


## Stellt die Kamera passend zur Ansicht ein. Ohne reframe bleiben Zoom
## und Blickrichtung, nur die Länge der Helix wird nachgeführt.
func _frame_camera(reframe: bool) -> void:
	var length := helix.helix_length()
	if not reframe:
		camera_rig.pan_limit = length * 0.5
		return
	match mode:
		SimulatorUI.Mode.EXPRESSION:
			camera_rig.frame(length, ExpressionStage.VIEW_HALF_HEIGHT, ExpressionStage.VIEW_CENTER_Y)
		SimulatorUI.Mode.REPLICATION:
			camera_rig.frame(length, ReplicationStage.VIEW_HALF_HEIGHT)
		_:
			camera_rig.frame(length)


## Start und Pause der laufenden Animation.
func toggle_play() -> void:
	match mode:
		SimulatorUI.Mode.EXPRESSION:
			if expression.playing:
				expression.pause()
			else:
				if expression.is_done():
					ui.show_sequences(sequence, sequence)
				expression.play()
				camera_rig.following = true
			ui.set_playing(expression.playing)
		SimulatorUI.Mode.REPLICATION:
			if replication.playing:
				replication.pause()
			else:
				if replication.is_done():
					ui.set_adopt_visible(false)
				replication.play()
				camera_rig.following = true
			ui.set_playing(replication.playing)


## Setzt die laufende Animation an den Anfang.
func restart_animation() -> void:
	if mode != SimulatorUI.Mode.MUTATION:
		_enter_mode(false)
		camera_rig.following = true
		camera_rig.pan_to(-camera_rig.pan_limit, 0.4)


## Zeigt die Fehler, die bei der Replikation geblieben sind, als Mutationen
## in der Ansicht „Mutation“. Übernommen werden die Fehler einer Kopie.
func adopt_replication_errors() -> void:
	var errors := replication.remaining_errors()
	if errors.is_empty():
		return
	var copy: int = errors[0]["daughter"]
	var chosen: Array = errors.filter(func(error: Dictionary) -> bool: return error["daughter"] == copy)
	set_mode(SimulatorUI.Mode.MUTATION)
	for error: Dictionary in chosen:
		var index: int = error["index"]
		var base: String = error["coding_base"]
		if index < sequence.length() and sequence.base_at(index) != base:
			apply_mutation(Mutator.substitute(sequence, index, base))
	if chosen.size() > 1:
		ui.show_notice("Kopie %d trug %d Fehler. Alle sind jetzt als Mutationen übernommen, angezeigt wird die letzte." % [copy + 1, chosen.size()])


func set_show_letters(enabled: bool) -> void:
	show_letters = enabled
	helix.show_letters = enabled
	expression.show_letters = enabled
	replication.show_letters = enabled


func _on_stage_status(text: String) -> void:
	var title := "Vom Gen zum Protein" if mode == SimulatorUI.Mode.EXPRESSION else "Replikation"
	ui.show_result("%s: %s" % [title, examples[example_index]["name"]], text)


# ---------------------------------------------------------------------------
# Fenster und Oberfläche
# ---------------------------------------------------------------------------

func is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


## Wechselt zwischen Vollbild und Fenster. F11, Alt+Eingabe und der Knopf
## im Bedienfeld rufen diese Funktion auf, Esc verlässt das Vollbild.
func toggle_fullscreen() -> void:
	if _fullscreen_busy:
		return
	_fullscreen_busy = true
	var wanted := not is_fullscreen()
	get_window().mode = Window.MODE_FULLSCREEN if wanted else Window.MODE_WINDOWED
	# Das Betriebssystem braucht einen Moment für den Wechsel, der Browser
	# etwas länger.
	if OS.has_feature("web"):
		await get_tree().create_timer(0.6).timeout
	else:
		for i in 3:
			await get_tree().process_frame
	_fullscreen_busy = false
	ui.set_fullscreen_state(is_fullscreen())
	if is_fullscreen() != wanted:
		if OS.has_feature("web"):
			ui.show_notice("Der Browser hat das Vollbild nicht freigegeben. Versuche es mit dem Vollbild-Knopf oder der Vollbild-Funktion des Browsers.")
		else:
			ui.show_notice(
				"Vollbild ist hier nicht möglich. Läuft das Programm eingebettet im "
				+ "Godot-Editor, schalte dort die Einbettung ab und starte es neu."
			)


## Setzt die Größe der Oberfläche und merkt sie sich für den nächsten Start.
func set_ui_scale(value: float) -> void:
	ui_scale = clampf(value, SimulatorUI.MIN_UI_SCALE, SimulatorUI.MAX_UI_SCALE)
	_update_content_scale()
	ui.set_ui_scale(ui_scale)
	ui.request_layout()
	var config := ConfigFile.new()
	config.set_value("oberflaeche", "groesse", ui_scale)
	config.save(SETTINGS_PATH)


## Der Maßstab der Oberfläche folgt der Fenstergröße: Ein Fenster mit
## 1600 Pixeln Höhe zeigt alles doppelt so groß wie eines mit 800. Schmale
## Fenster bremsen den Maßstab, damit die Felder hineinpassen. Mehr Breite
## vergrößert nichts, sie kommt allein der 3D-Ansicht zugute.
func _update_content_scale() -> void:
	var window := get_window()
	var size := Vector2(window.size)
	# Im Browser zählt die Fenstergröße in Gerätepixeln. Ein Handy hat davon
	# drei pro sichtbarem Punkt, deshalb gelten die Grenzen dort entsprechend
	# höher. Sonst würde die Schrift auf kleinen Bildschirmen winzig.
	var pixel_ratio := _device_pixel_ratio()
	var lowest := 0.5 if pixel_ratio < 1.5 else 1.0
	var automatic := clampf(minf(size.y / BASE_HEIGHT, size.x / BASE_WIDTH), lowest * pixel_ratio, 4.0 * pixel_ratio)
	var factor := automatic * ui_scale
	if not is_equal_approx(window.content_scale_factor, factor):
		window.content_scale_factor = factor


## Gerätepixel pro sichtbarem Punkt. Nur im Browser von Bedeutung, auf dem
## Desktop liefert Godot hier 1.
func _device_pixel_ratio() -> float:
	if not OS.has_feature("web"):
		return 1.0
	return maxf(DisplayServer.screen_get_scale(), 1.0)


func _on_layout_changed(areas: Array[Rect2]) -> void:
	camera_rig.set_view_areas(areas, get_viewport().get_visible_rect().size)


func _load_ui_scale() -> float:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return 1.0
	var value: Variant = config.get_value("oberflaeche", "groesse", 1.0)
	if value is float or value is int:
		return clampf(value, SimulatorUI.MIN_UI_SCALE, SimulatorUI.MAX_UI_SCALE)
	return 1.0


## Liest data/sequences.json. Ungültige Einträge werden übersprungen.
func _load_examples() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SEQUENCES_PATH))
	if parsed is Array:
		for entry: Variant in parsed:
			if entry is Dictionary and DnaSequence.is_valid(str(entry.get("sequenz", ""))):
				# "lesebeginn" zählt in der Datei ab 1, intern ab 0. Fehlt
				# die Angabe, beginnt das Ablesen am ersten ATG.
				var reading_start := int(entry.get("lesebeginn", 0)) - 1
				var disease: Variant = entry.get("krankheit", {})
				result.append({
					"name": str(entry.get("name", "Ohne Namen")),
					"description": str(entry.get("beschreibung", "")),
					"gene": str(entry.get("gen", "")),
					"sequence": DnaSequence.new(str(entry["sequenz"]), reading_start, int(entry.get("erste_aminosaeure", 1))),
					"disease": disease if disease is Dictionary else {},
				})
			else:
				push_warning("Ungültiger Eintrag in %s übersprungen" % SEQUENCES_PATH)
	if result.is_empty():
		push_warning("Keine Sequenzen gefunden, nutze eine eingebaute Sequenz")
		result.append({
			"name": "Eingebaute Sequenz",
			"description": "",
			"gene": "",
			"sequence": DnaSequence.new("ATGGCCATTGTAATGGGCCGCTGA"),
			"disease": {},
		})
	return result
