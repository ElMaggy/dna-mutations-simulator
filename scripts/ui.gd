class_name SimulatorUI
extends CanvasLayer
## Die Bedienoberfläche: links das Bedienfeld mit den drei Ansichten, unten
## die Leiste mit Ergebnis, Codons und Aminosäuren.
##
## Dieses Skript zeigt nur an und meldet Klicks als Signale. Was daraufhin
## passiert, entscheidet main.gd.

## Die drei Ansichten des Programms.
enum Mode { MUTATION, EXPRESSION, REPLICATION }

signal mode_selected(mode: int)
signal example_selected(index: int)
signal auto_rotate_toggled(enabled: bool)
signal letters_toggled(enabled: bool)
## Der Nutzer hat am Regler eine neue Größe der Oberfläche gewählt.
signal ui_scale_changed(value: float)
## Die Felder haben ihre Größe geändert. areas sind die Flächen, die für
## die 3D-Ansicht frei bleiben. Die Kamera sucht sich die passendste aus.
signal layout_changed(areas: Array[Rect2])
## Der Nutzer hat den Vollbild-Knopf gedrückt.
signal fullscreen_requested

## Ansicht „Mutation“. action ist einer der Schlüssel aus MUTATION_ACTIONS.
signal mutation_requested(action: String)
signal disease_requested
signal undo_requested
signal reset_requested

## Ansichten „Gen zu Protein“ und „Replikation“.
signal play_requested
signal restart_requested
signal speed_changed(value: float)
signal error_rate_changed(value: float)
signal proofreading_toggled(enabled: bool)
signal adopt_errors_requested

const BASE_NAMES := {"A": "Adenin", "T": "Thymin", "C": "Cytosin", "G": "Guanin"}
const MODE_NAMES := ["Mutation", "Gen zu Protein", "Replikation"]
## Knöpfe für zufällige Mutationen: [Schlüssel, Beschriftung, Tooltip].
const POINT_ACTIONS := [
	["swap", "Tausch", "Tauscht eine zufällige Base im Gen"],
	["insert", "Einfügen", "Fügt an zufälliger Stelle eine Base ein"],
	["delete", "Löschen", "Entfernt eine zufällige Base"],
]
const SEGMENT_ACTIONS := [
	["duplicate", "Verdoppeln", "Verdoppelt einen Abschnitt von 3 bis 12 Basen"],
	["invert", "Umdrehen", "Dreht einen Abschnitt von 3 bis 12 Basen um"],
	["segment_delete", "Löschen", "Entfernt einen Abschnitt von 3 bis 12 Basen"],
]
const DIM := Color(1.0, 1.0, 1.0, 0.45)
const CHANGED_COLOR := Color(1.0, 0.75, 0.2, 0.30)
const REMOVED_COLOR := Color(1.0, 0.3, 0.3, 0.30)
const ACTIVE_COLOR := Color(0.55, 0.7, 1.0, 0.40)
const MIN_UI_SCALE := 0.6
const MAX_UI_SCALE := 2.0
const MARGIN := 16
## Unter dieser Breite klappt das Bedienfeld von selbst ein.
const NARROW_WIDTH := 700.0

var _mode: int = Mode.MUTATION
var _mono_font: SystemFont

# Bedienfeld links
var _side_panel: PanelContainer
var _side_scroll: ScrollContainer
var _side_box: VBoxContainer
var _collapse_button: Button
var _mode_buttons: Array[Button] = []
var _example_picker: OptionButton
var _description_label: Label
var _mode_boxes: Array[Control] = []
var _disease_button: Button
var _undo_button: Button
var _reset_button: Button
var _causes_label: Label
var _playback_box: Control
var _play_button: Button
var _speed_slider: HSlider
var _speed_label: Label
var _error_slider: HSlider
var _error_label: Label
var _stats_label: Label
var _adopt_button: Button
var _scale_slider: HSlider
var _scale_label: Label
var _fullscreen_button: Button
var _rotate_box: CheckBox

# Hinweis oben rechts
var _notice_panel: PanelContainer
var _notice_label: Label
var _notice_id: int = 0

# Leiste unten
var _bottom_panel: PanelContainer
var _result_title: Label
var _result_text: Label
var _result_small: Label
var _codon_scroll: ScrollContainer
var _codon_box: VBoxContainer
var _before_caption: Label
var _before_flow: HFlowContainer
var _after_caption: Label
var _codon_flow: HFlowContainer
## Die Blöcke der gelesenen Codons in der unteren Reihe, der Reihe nach.
var _codon_blocks: Array[PanelContainer] = []
var _active_codon: int = -1

var _collapsed: bool = false
var _was_narrow: bool = false
var _layout_pending: bool = false
var _layout_again: bool = false
var _dragging_scale: bool = false


func _ready() -> void:
	_mono_font = SystemFont.new()
	_mono_font.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "DejaVu Sans Mono", "monospace"])
	_build_layout()
	set_mode(Mode.MUTATION)
	get_tree().root.size_changed.connect(request_layout)
	request_layout()


# ---------------------------------------------------------------------------
# Inhalte setzen (aufgerufen von main.gd)
# ---------------------------------------------------------------------------

## Füllt die Auswahlliste mit den Namen der Sequenzen.
func set_examples(names: PackedStringArray) -> void:
	_example_picker.clear()
	for example_name in names:
		_example_picker.add_item(example_name)


## Zeigt in der Auswahlliste den Eintrag mit dieser Nummer an.
func select_example(index: int) -> void:
	_example_picker.select(index)


## Wechselt die Ansicht im Bedienfeld. Löst kein Signal aus.
func set_mode(mode: int) -> void:
	_mode = mode
	for index in _mode_buttons.size():
		_mode_buttons[index].set_pressed_no_signal(index == mode)
	for index in _mode_boxes.size():
		_mode_boxes[index].visible = index == mode
	_playback_box.visible = mode != Mode.MUTATION
	_rotate_box.disabled = mode == Mode.REPLICATION
	request_layout()


func mode() -> int:
	return _mode


## Beschreibung des gewählten Eintrags. has_disease blendet den Knopf für
## die Krankheits-Mutation ein.
func show_entry(description: String, has_disease: bool) -> void:
	_description_label.text = description
	_description_label.visible = not description.is_empty()
	_disease_button.visible = has_disease
	request_layout()


## Schaltet Rückgängig und Zurücksetzen frei, sobald es Mutationen gibt.
func set_history_size(count: int) -> void:
	_undo_button.disabled = count == 0
	_reset_button.disabled = count == 0


## Text in der unteren Leiste: Überschrift, Erklärung und eine kleine
## Zusatzzeile, zum Beispiel zur Ursache.
func show_result(title: String, text: String, small: String = "") -> void:
	_result_title.text = title
	_result_text.text = text
	_result_text.visible = not text.is_empty()
	_result_small.text = small
	_result_small.visible = not small.is_empty()
	request_layout()


## Zeigt die Sequenz als Codons mit Aminosäuren. Unterscheidet sich current
## von original, erscheint darüber die Reihe „Vorher“ und die veränderten
## Stellen sind farbig hinterlegt. marked_bases sind Positionen in current,
## die als frisch verändert hervorgehoben werden.
func show_sequences(original: DnaSequence, current: DnaSequence, marked_bases: Array[int] = []) -> void:
	_clear_flow(_before_flow)
	_clear_flow(_codon_flow)
	_codon_blocks.clear()
	_active_codon = -1
	var changed := original.bases != current.bases
	_before_caption.visible = changed
	_before_flow.visible = changed
	_after_caption.text = "Nachher" if changed else "Sequenz in Codons, darunter die Aminosäuren"

	var difference := Mutator.protein_difference(original, current)
	var prefix: int = difference["prefix"]
	if changed:
		var before_marks := {}
		for offset in int(difference["before_count"]):
			before_marks[prefix + offset] = REMOVED_COLOR
		_fill_flow(_before_flow, original, before_marks, {}, -1, false)

	var after_marks := {}
	for offset in int(difference["after_count"]):
		after_marks[prefix + offset] = CHANGED_COLOR
	var base_marks := {}
	for position in marked_bases:
		base_marks[position] = true
	# Fehlt im neuen Protein etwas, zeigt ein roter Strich die Lücke.
	var gap_at := prefix if changed and difference["after_count"] == 0 and difference["before_count"] > 0 else -1
	_fill_flow(_codon_flow, current, after_marks, base_marks, gap_at, true)
	request_layout()


## Hebt in der Codon-Reihe das Codon hervor, das gerade gelesen wird.
## -1 nimmt die Hervorhebung weg.
func highlight_codon(codon_index: int) -> void:
	if _active_codon >= 0 and _active_codon < _codon_blocks.size():
		_set_block_color(_codon_blocks[_active_codon], _codon_blocks[_active_codon].get_meta("color"))
	_active_codon = codon_index
	if codon_index >= 0 and codon_index < _codon_blocks.size():
		var block := _codon_blocks[codon_index]
		_set_block_color(block, ACTIVE_COLOR)
		_codon_scroll.ensure_control_visible(block)


## Beschriftet den Start-Knopf der Animationen.
func set_playing(playing: bool, done: bool = false) -> void:
	if playing:
		_play_button.text = "Pause"
	else:
		_play_button.text = "Noch einmal" if done else "Start"


## Zahlen zur Replikation unter den Reglern.
func set_stats(copied: int, errors: int, repaired: int, remaining: int) -> void:
	_stats_label.text = "Kopierte Basen: %d\nFehler: %d · behoben: %d · geblieben: %d" % [copied, errors, repaired, remaining]


## Blendet den Knopf ein, der gebliebene Kopierfehler als Mutation zeigt.
func set_adopt_visible(shown: bool) -> void:
	if _adopt_button.visible != shown:
		_adopt_button.visible = shown
		request_layout()


## Stellt den Regler auf eine Größe, ohne ein Signal auszulösen.
func set_ui_scale(value: float) -> void:
	_scale_slider.set_value_no_signal(value)
	_update_scale_label()


## Beschriftet den Vollbild-Knopf passend zum aktuellen Zustand.
func set_fullscreen_state(fullscreen: bool) -> void:
	_fullscreen_button.text = "Vollbild verlassen (F11)" if fullscreen else "Vollbild (F11)"


## Zeigt oben rechts für einige Sekunden einen Hinweis an.
func show_notice(text: String, seconds: float = 6.0) -> void:
	_notice_label.text = text
	_notice_panel.visible = true
	_notice_id += 1
	var my_id := _notice_id
	await get_tree().create_timer(seconds).timeout
	# Ein neuerer Hinweis bleibt stehen, nur der eigene wird ausgeblendet.
	if my_id == _notice_id:
		_notice_panel.visible = false


## Klappt das Bedienfeld ein oder aus.
func set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	_side_scroll.visible = not collapsed
	_collapse_button.text = "+" if collapsed else "–"
	_collapse_button.tooltip_text = "Bedienfeld ausklappen" if collapsed else "Bedienfeld einklappen"
	request_layout()


func is_collapsed() -> bool:
	return _collapsed


# ---------------------------------------------------------------------------
# Anpassung an die Fenstergröße
# ---------------------------------------------------------------------------

## Passt die Felder an die Fenstergröße an. Mehrere Aufrufe im selben
## Augenblick werden zu einem zusammengefasst.
func request_layout() -> void:
	if not is_inside_tree() or _side_panel == null:
		return
	if _layout_pending:
		# Läuft schon eine Anpassung, folgt danach noch eine mit den
		# neuesten Maßen.
		_layout_again = true
		return
	_layout_pending = true
	_update_layout()


## Die freien Flächen für die 3D-Ansicht: rechts neben dem Bedienfeld und
## unter ihm. In breiten Fenstern passt die erste besser, in hohen die zweite.
func free_areas() -> Array[Rect2]:
	var view := _view_size()
	var side := _side_panel.get_global_rect()
	var bottom := _bottom_panel.get_global_rect().position.y
	var areas: Array[Rect2] = []
	if not _collapsed and view.x - side.end.x >= 120.0:
		areas.append(Rect2(side.end.x, 0.0, view.x - side.end.x, maxf(bottom, 1.0)))
	if bottom - side.end.y >= 60.0 or areas.is_empty():
		areas.append(Rect2(0.0, side.end.y, view.x, maxf(bottom - side.end.y, 1.0)))
	return areas


func _view_size() -> Vector2:
	return get_viewport().get_visible_rect().size


func _update_layout() -> void:
	# Einen Moment warten, bis Godot die neuen Größen berechnet hat.
	await get_tree().process_frame
	var view := _view_size()

	var narrow := view.x < NARROW_WIDTH
	if narrow != _was_narrow:
		_was_narrow = narrow
		_collapsed = narrow
		_side_scroll.visible = not narrow
		_collapse_button.text = "+" if narrow else "–"
	_side_panel.custom_minimum_size.x = 0.0 if _collapsed else minf(310.0, view.x - 2 * MARGIN)
	await get_tree().process_frame

	# Die Codon-Reihen dürfen höchstens ein knappes Viertel der Höhe
	# belegen, der Rest lässt sich scrollen.
	var codon_height := _codon_box.get_combined_minimum_size().y
	_codon_scroll.custom_minimum_size.y = minf(codon_height, maxf(view.y * 0.23, 96.0))
	await get_tree().process_frame

	# Das Bedienfeld nutzt die Höhe über der Leiste. Reicht sie nicht,
	# lässt sich sein Inhalt scrollen.
	var used_by_frame := _side_panel.size.y - _side_scroll.size.y
	var available := view.y - 2 * MARGIN - _bottom_panel.size.y - 8.0 - used_by_frame
	var wanted := _side_box.get_combined_minimum_size().y
	_side_scroll.custom_minimum_size.y = minf(wanted, maxf(available, 40.0))
	await get_tree().process_frame

	_layout_pending = false
	if _layout_again:
		_layout_again = false
		request_layout()
		return
	layout_changed.emit(free_areas())


# ---------------------------------------------------------------------------
# Codon-Reihen
# ---------------------------------------------------------------------------

func _clear_flow(flow: HFlowContainer) -> void:
	for child in flow.get_children():
		flow.remove_child(child)
		child.queue_free()


## Füllt eine Reihe mit Blöcken: je ein Codon und darunter die Aminosäure.
## codon_colors hinterlegt einzelne Codons farbig (Nummer des Codons ->
## Farbe), base_marks einzelne Basen (Position -> true). gap_before setzt
## vor dieses Codon einen roten Strich. Mit track merkt sich die Reihe
## ihre Blöcke für highlight_codon().
func _fill_flow(flow: HFlowContainer, sequence: DnaSequence, codon_colors: Dictionary, base_marks: Dictionary, gap_before: int, track: bool) -> void:
	var translation := sequence.translate()
	var bases := sequence.bases
	var read_start := translation.start if translation.start >= 0 else bases.length()
	var read_end := translation.end if translation.start >= 0 else bases.length()

	# Basen vor dem Start-Codon werden nicht übersetzt.
	_add_untranslated(flow, bases.substr(0, read_start), 0, base_marks)
	for index in translation.codons.size():
		if index == gap_before:
			_add_gap(flow)
		var codon := translation.codons[index]
		var letter := CodonTable.amino_for(codon)
		var number := sequence.first_codon_number + index
		var tooltip := "%s steht für %s" % [codon, CodonTable.full_name(letter)]
		if letter != CodonTable.STOP:
			tooltip += "\nAminosäure %d, %s" % [number, CodonTable.property_name(letter)]
		var color: Color = codon_colors.get(index, Color.TRANSPARENT)
		var block := _add_block(flow, read_start + index * 3, codon, CodonTable.short_name(letter), false, tooltip, color, base_marks)
		if track:
			_codon_blocks.append(block)
	if gap_before == translation.codons.size():
		_add_gap(flow)
	# Basen hinter dem Stopp-Codon oder ein unvollständiger Rest.
	_add_untranslated(flow, bases.substr(read_end), read_end, base_marks)


func _add_untranslated(flow: HFlowContainer, bases: String, first_index: int, base_marks: Dictionary) -> void:
	var index := 0
	while index < bases.length():
		_add_block(flow, first_index + index, bases.substr(index, 3), "", true, "Wird nicht übersetzt", Color.TRANSPARENT, base_marks)
		index += 3


## Ein roter Strich: Hier fehlt im Protein etwas.
func _add_gap(flow: HFlowContainer) -> void:
	var gap := ColorRect.new()
	gap.color = Color(1.0, 0.35, 0.35)
	gap.custom_minimum_size = Vector2(3, 36)
	gap.tooltip_text = "Hier fehlen Aminosäuren"
	flow.add_child(gap)


func _add_block(flow: HFlowContainer, first_index: int, bases: String, amino_text: String, dimmed: bool, tooltip: String, color: Color, base_marks: Dictionary) -> PanelContainer:
	var block := PanelContainer.new()
	block.tooltip_text = tooltip
	block.mouse_filter = Control.MOUSE_FILTER_STOP
	block.set_meta("color", color)
	_set_block_color(block, color)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	block.add_child(column)

	var letters := HBoxContainer.new()
	letters.add_theme_constant_override("separation", 0)
	letters.alignment = BoxContainer.ALIGNMENT_CENTER
	letters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for offset in bases.length():
		var base := bases[offset]
		var letter := Label.new()
		letter.text = base
		letter.add_theme_font_override("font", _mono_font)
		letter.add_theme_font_size_override("font_size", 17)
		var base_color: Color = HelixBuilder.BASE_COLORS.get(base, Color.WHITE)
		letter.add_theme_color_override("font_color", base_color)
		letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if base_marks.has(first_index + offset):
			# Frisch veränderte Base: heller Hintergrund.
			var mark := StyleBoxFlat.new()
			mark.bg_color = Color(1.0, 1.0, 1.0, 0.28)
			mark.set_corner_radius_all(3)
			letter.add_theme_stylebox_override("normal", mark)
		letters.add_child(letter)
	column.add_child(letters)

	var amino := Label.new()
	amino.text = amino_text if not amino_text.is_empty() else "·"
	amino.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	amino.add_theme_font_size_override("font_size", 12)
	amino.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(amino)

	if dimmed:
		block.modulate = DIM
	flow.add_child(block)
	return block


func _set_block_color(block: PanelContainer, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	style.content_margin_left = 3
	style.content_margin_right = 3
	block.add_theme_stylebox_override("panel", style)


# ---------------------------------------------------------------------------
# Aufbau der Felder
# ---------------------------------------------------------------------------

func _build_layout() -> void:
	# Alle reinen Layout-Knoten ignorieren die Maus, damit Klicks neben den
	# Feldern bei der Kamera ankommen.
	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		root.add_theme_constant_override(side, MARGIN)
	add_child(root)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	root.add_child(column)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top_row)
	top_row.add_child(_build_side_panel())
	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(top_spacer)
	_notice_panel = _make_panel()
	_notice_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_notice_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice_panel.visible = false
	_notice_label = Label.new()
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.custom_minimum_size = Vector2(300, 0)
	_notice_panel.add_child(_notice_label)
	top_row.add_child(_notice_panel)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(spacer)

	column.add_child(_build_bottom_panel())


func _build_side_panel() -> PanelContainer:
	_side_panel = _make_panel()
	_side_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	_side_panel.add_child(outer)

	# Die Kopfzeile bleibt immer sichtbar, auch wenn das Feld eingeklappt ist.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	outer.add_child(header)
	var title := Label.new()
	title.text = "DNA-Mutations-Simulator"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_collapse_button = Button.new()
	_collapse_button.text = "–"
	_collapse_button.tooltip_text = "Bedienfeld einklappen"
	_collapse_button.custom_minimum_size = Vector2(32, 0)
	_collapse_button.pressed.connect(func() -> void: set_collapsed(not _collapsed))
	header.add_child(_collapse_button)

	_side_scroll = ScrollContainer.new()
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(_side_scroll)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.add_child(box)
	_side_box = box

	# Die drei Ansichten als Umschalter.
	var modes := HFlowContainer.new()
	modes.add_theme_constant_override("h_separation", 4)
	modes.add_theme_constant_override("v_separation", 4)
	var group := ButtonGroup.new()
	for index in MODE_NAMES.size():
		var button := Button.new()
		button.text = MODE_NAMES[index]
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_font_size_override("font_size", 14)
		button.pressed.connect(_on_mode_pressed.bind(index))
		modes.add_child(button)
		_mode_buttons.append(button)
	box.add_child(modes)

	box.add_child(_make_small_label("Sequenz oder Krankheit"))
	_example_picker = OptionButton.new()
	_example_picker.fit_to_longest_item = false
	_example_picker.clip_text = true
	_example_picker.item_selected.connect(func(index: int) -> void: example_selected.emit(index))
	box.add_child(_example_picker)

	_description_label = _make_small_label("")
	_description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_description_label)

	_mode_boxes = [_build_mutation_box(), _build_expression_box(), _build_replication_box()]
	box.add_child(_build_playback_box())
	for mode_box in _mode_boxes:
		box.add_child(mode_box)

	box.add_child(HSeparator.new())
	box.add_child(_build_display_section())
	return _side_panel


## Ansicht „Mutation“: Krankheit auslösen, zufällige Mutationen, Ursachen.
func _build_mutation_box() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	_disease_button = Button.new()
	_disease_button.text = "Krankheits-Mutation auslösen"
	_disease_button.tooltip_text = "Wendet die echte Mutation dieser Krankheit auf die gesunde Sequenz an"
	_disease_button.pressed.connect(func() -> void: disease_requested.emit())
	box.add_child(_disease_button)

	box.add_child(_make_small_label("Einzelne Base, zufällige Stelle"))
	box.add_child(_make_action_row(POINT_ACTIONS))
	box.add_child(_make_small_label("Ganzer Abschnitt, zufällige Stelle"))
	box.add_child(_make_action_row(SEGMENT_ACTIONS))

	var history_row := HBoxContainer.new()
	_undo_button = _make_row_button(history_row, "Rückgängig", "Nimmt die letzte Mutation zurück")
	_undo_button.pressed.connect(func() -> void: undo_requested.emit())
	_reset_button = _make_row_button(history_row, "Zurücksetzen", "Zurück zur Ausgangssequenz")
	_reset_button.pressed.connect(func() -> void: reset_requested.emit())
	box.add_child(history_row)

	# Die Ursachen als kleiner Text zum Aufklappen.
	var causes_button := Button.new()
	causes_button.text = "Woher kommen Mutationen?"
	causes_button.toggle_mode = true
	causes_button.add_theme_font_size_override("font_size", 13)
	box.add_child(causes_button)
	var lines := PackedStringArray()
	for cause: Array in Mutator.GENERAL_CAUSES:
		lines.append("%s: %s" % [cause[0], cause[1]])
	_causes_label = _make_small_label("\n\n".join(lines))
	_causes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_causes_label.visible = false
	causes_button.toggled.connect(func(pressed: bool) -> void:
		_causes_label.visible = pressed
		request_layout()
	)
	box.add_child(_causes_label)
	return box


## Start, Neustart und Tempo: gemeinsam für beide Animationen.
func _build_playback_box() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var row := HBoxContainer.new()
	_play_button = _make_row_button(row, "Start", "Startet oder pausiert die Animation")
	_play_button.pressed.connect(func() -> void: play_requested.emit())
	var restart := _make_row_button(row, "Von vorn", "Setzt die Animation an den Anfang")
	restart.pressed.connect(func() -> void: restart_requested.emit())
	box.add_child(row)

	_speed_label = _make_small_label("")
	box.add_child(_speed_label)
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 0.25
	_speed_slider.max_value = 4.0
	_speed_slider.step = 0.25
	_speed_slider.value = 1.0
	_speed_slider.value_changed.connect(func(value: float) -> void:
		_speed_label.text = "Tempo: %s-fach" % String.num(value, 2).replace(".", ",")
		speed_changed.emit(value)
	)
	box.add_child(_speed_slider)
	_speed_label.text = "Tempo: 1-fach"
	_playback_box = box
	return box


## Ansicht „Gen zu Protein“: nur ein kurzer Erklärtext, gesteuert wird oben.
func _build_expression_box() -> Control:
	var box := VBoxContainer.new()
	var note := _make_small_label(
		"Erst entsteht aus der DNA die mRNA, dann baut das Ribosom daraus die Kette der Aminosäuren. "
		+ "Kugelfarben: sandfarben unpolar, grün polar, rot sauer, blau basisch."
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	return box


## Ansicht „Replikation“: Fehlerrate, Korrekturlesen, Zahlen.
func _build_replication_box() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	_error_label = _make_small_label("")
	box.add_child(_error_label)
	_error_slider = HSlider.new()
	_error_slider.min_value = 0.0
	_error_slider.max_value = 20.0
	_error_slider.step = 1.0
	_error_slider.value = 0.0
	_error_slider.tooltip_text = "Wie oft die Polymerase eine falsche Base einbaut. Zum Zuschauen stark überhöht."
	_error_slider.value_changed.connect(func(value: float) -> void:
		_update_error_label()
		error_rate_changed.emit(value / 100.0)
	)
	box.add_child(_error_slider)
	_update_error_label()

	var proofreading := CheckBox.new()
	proofreading.text = "Korrekturlesen"
	proofreading.button_pressed = true
	proofreading.tooltip_text = "Die Polymerase prüft jede neue Base und entfernt die meisten Fehler sofort"
	proofreading.toggled.connect(func(pressed: bool) -> void: proofreading_toggled.emit(pressed))
	box.add_child(proofreading)

	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override("font_size", 14)
	box.add_child(_stats_label)
	set_stats(0, 0, 0, 0)

	_adopt_button = Button.new()
	_adopt_button.text = "Gebliebene Fehler als Mutation ansehen"
	_adopt_button.add_theme_font_size_override("font_size", 13)
	_adopt_button.tooltip_text = "Wechselt zur Ansicht Mutation und zeigt, was die Fehler für das Protein bedeuten"
	_adopt_button.visible = false
	_adopt_button.pressed.connect(func() -> void: adopt_errors_requested.emit())
	box.add_child(_adopt_button)

	var note := _make_small_label(
		"Grau: alter Strang. Türkis: neuer Strang. In einer echten Zelle bleibt nach Korrekturlesen "
		+ "und Reparatur nur etwa ein Fehler pro Milliarde kopierter Basen."
	)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	return box


## Aufklappbarer Abschnitt mit Anzeige-Einstellungen und Steuerung.
func _build_display_section() -> Control:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	var toggle := Button.new()
	toggle.text = "Anzeige und Steuerung"
	toggle.toggle_mode = true
	toggle.add_theme_font_size_override("font_size", 13)
	section.add_child(toggle)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	content.visible = false
	section.add_child(content)
	toggle.toggled.connect(func(pressed: bool) -> void:
		content.visible = pressed
		request_layout()
	)

	_rotate_box = CheckBox.new()
	_rotate_box.text = "Eigendrehung"
	_rotate_box.button_pressed = true
	_rotate_box.toggled.connect(func(pressed: bool) -> void: auto_rotate_toggled.emit(pressed))
	content.add_child(_rotate_box)

	var letters_box := CheckBox.new()
	letters_box.text = "Buchstaben anzeigen"
	letters_box.button_pressed = true
	letters_box.toggled.connect(func(pressed: bool) -> void: letters_toggled.emit(pressed))
	content.add_child(letters_box)

	# Größe der Oberfläche. Der neue Wert gilt erst beim Loslassen, sonst
	# würde der Regler unter der Maus wegspringen.
	_scale_label = _make_small_label("")
	content.add_child(_scale_label)
	_scale_slider = HSlider.new()
	_scale_slider.min_value = MIN_UI_SCALE
	_scale_slider.max_value = MAX_UI_SCALE
	_scale_slider.step = 0.1
	_scale_slider.value = 1.0
	_scale_slider.tooltip_text = "Größe von Schrift und Feldern"
	_scale_slider.drag_started.connect(func() -> void: _dragging_scale = true)
	_scale_slider.drag_ended.connect(_on_scale_drag_ended)
	_scale_slider.value_changed.connect(_on_scale_value_changed)
	content.add_child(_scale_slider)
	_update_scale_label()

	_fullscreen_button = Button.new()
	_fullscreen_button.text = "Vollbild (F11)"
	_fullscreen_button.tooltip_text = "Auch mit F11 oder Alt+Eingabe, zurück mit Esc"
	_fullscreen_button.pressed.connect(func() -> void: fullscreen_requested.emit())
	content.add_child(_fullscreen_button)

	content.add_child(_make_small_label(
		"Linke Maustaste: drehen\nMausrad: zoomen\nRechte Maustaste: verschieben\nR: Ansicht zurücksetzen\nF11: Vollbild, Esc: zurück\n\nTouch: ein Finger dreht, zwei Finger zoomen und verschieben"
	))
	return section


func _build_bottom_panel() -> PanelContainer:
	_bottom_panel = _make_panel()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	_bottom_panel.add_child(box)

	# Kopfzeile: links die Überschrift, rechts die Legende der Basen.
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 14)
	box.add_child(header)
	_result_title = Label.new()
	_result_title.add_theme_font_size_override("font_size", 17)
	_result_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_result_title)
	for base: String in ["A", "T", "C", "G"]:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		var swatch := ColorRect.new()
		swatch.color = HelixBuilder.BASE_COLORS[base]
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(swatch)
		item.add_child(_make_small_label("%s %s" % [base, BASE_NAMES[base]]))
		header.add_child(item)
	header.add_child(_make_small_label("A paart mit T, C mit G"))

	_result_text = Label.new()
	_result_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_text.add_theme_font_size_override("font_size", 14)
	box.add_child(_result_text)
	_result_small = _make_small_label("")
	_result_small.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_result_small)

	_codon_scroll = ScrollContainer.new()
	_codon_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_codon_scroll)
	_codon_box = VBoxContainer.new()
	_codon_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codon_box.add_theme_constant_override("separation", 4)
	_codon_scroll.add_child(_codon_box)

	_before_caption = _make_small_label("Vorher")
	_codon_box.add_child(_before_caption)
	_before_flow = _make_codon_flow()
	_before_flow.modulate = Color(1.0, 1.0, 1.0, 0.75)
	_codon_box.add_child(_before_flow)
	_after_caption = _make_small_label("Sequenz in Codons, darunter die Aminosäuren")
	_codon_box.add_child(_after_caption)
	_codon_flow = _make_codon_flow()
	_codon_box.add_child(_codon_flow)
	return _bottom_panel


func _make_codon_flow() -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	return flow


## Eine Reihe gleich breiter Knöpfe für zufällige Mutationen.
func _make_action_row(actions: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	for action: Array in actions:
		var button := _make_row_button(row, action[1], action[2])
		button.pressed.connect(func() -> void: mutation_requested.emit(action[0]))
	return row


func _make_row_button(row: HBoxContainer, text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 14)
	button.clip_text = true
	row.add_child(button)
	return button


func _on_mode_pressed(index: int) -> void:
	if index != _mode:
		mode_selected.emit(index)
	else:
		# Ein Klick auf die aktive Ansicht darf sie nicht abwählen.
		_mode_buttons[index].set_pressed_no_signal(true)


func _on_scale_value_changed(value: float) -> void:
	_update_scale_label()
	# Tastatur und Mausrad ändern den Wert ohne Ziehen, dann gilt er sofort.
	if not _dragging_scale:
		ui_scale_changed.emit(value)


func _on_scale_drag_ended(value_changed: bool) -> void:
	_dragging_scale = false
	if value_changed:
		ui_scale_changed.emit(_scale_slider.value)


func _update_scale_label() -> void:
	_scale_label.text = "Größe der Oberfläche: %d %%" % roundi(_scale_slider.value * 100.0)


func _update_error_label() -> void:
	var percent := roundi(_error_slider.value)
	if percent == 0:
		_error_label.text = "Fehlerrate: 0 % (fehlerfreie Kopie)"
	else:
		_error_label.text = "Fehlerrate: %d %% der kopierten Basen" % percent


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.15, 0.88)
	style.border_color = Color(1.0, 1.0, 1.0, 0.08)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_small_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.modulate = Color(1.0, 1.0, 1.0, 0.7)
	return label
