extends SceneTree
## Test für die Hauptszene: Helix, Kamera und Bedienoberfläche.
##
## Start im Projektordner:
##   godot --headless --path . -s tests/test_scene.gd
##
## Ist die Umgebungsvariable DNA_SHOT_DIR gesetzt und läuft der Test mit
## Fenster (ohne --headless), speichert er dort Bildschirmfotos.

var _passed := 0
var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node3D = scene.instantiate()
	root.add_child(main)
	await _frames(8)

	var helix: HelixBuilder = main.get_node("Helix")
	var rig: OrbitCamera = main.get_node("KameraDrehpunkt")
	var ui: SimulatorUI = main.get_node("Oberflaeche")

	print("Helix")
	_equal(helix.pair_count(), 35, "Demo-Gen: 35 Basenpaare")
	_equal(helix.get_child_count(), 35, "ein Knoten pro Basenpaar")
	# Zwei Hälften (je ein Nukleotid) und die Wasserstoffbrücken
	_equal(helix.pair_node(0).get_child_count(), 3, "ein Basenpaar besteht aus zwei Hälften und den Wasserstoffbrücken")
	_check(helix.half_node(0, 0).mesh != null and helix.half_node(0, 1).mesh != null, "jede Hälfte hat ihr Mesh")
	# GC ATG ...: Index 0 ist G-C, Index 2 ist A-T
	_check(helix.has_bonds(0) and helix.has_bonds(2), "passende Basenpaare haben Wasserstoffbrücken")
	_check(helix.half_node(0, 0).mesh == helix.half_node(1, 1).mesh == false, "verschiedene Nukleotide haben verschiedene Meshes")
	_check(helix.half_node(0, 0).mesh == helix.half_node(5, 0).mesh, "gleiche Nukleotide teilen sich ein Mesh (G an Index 0 und 5)")
	var bonds_gc: ArrayMesh = helix._bond_mesh_for("G", "C")
	var bonds_at: ArrayMesh = helix._bond_mesh_for("A", "T")
	_check(bonds_gc.surface_get_array_len(0) * 2 == bonds_at.surface_get_array_len(0) * 3, "G-C hat drei Wasserstoffbrücken, A-T zwei")
	_check(helix._split_of("A", "T") > 0.5 and helix._split_of("C", "G") < 0.5, "große Basen (A, G) sind länger als kleine (T, C)")
	helix.set_opening(3, 1.0)
	_check(not helix.has_bonds(3), "geöffnetes Basenpaar: Wasserstoffbrücken gelöst")
	_check(helix.half_node(3, 0).position.length() > 0.4, "geöffnetes Basenpaar: Hälften rücken auseinander")
	helix.set_opening(3, 0.0)
	_check(helix.has_bonds(3) and helix.half_node(3, 0).position.is_zero_approx(), "geschlossen: alles wieder an seinem Platz")
	helix.set_half_visible(4, 1, false)
	_check(not helix.has_bonds(4) and not helix.letter(4, 1).is_visible_in_tree(), "ohne Partner: keine Brücken, kein Buchstabe")
	helix.set_half_visible(4, 1, true)
	helix.set_strand_base(4, 1, "A")
	_check(not helix.is_matched(4) and not helix.has_bonds(4), "falsch gepaart (G mit A): keine Wasserstoffbrücken")
	helix.set_strand_base(4, 1, "C")
	_check(helix.is_matched(4) and helix.has_bonds(4), "wieder richtig gepaart: Brücken sind zurück")
	var first_tube := helix.strand_position(0, 0)
	_check(first_tube.distance_to(helix.to_local(helix.pair_node(0).to_global(Vector3(0, 0, helix.radius)))) < 0.001, "Zucker von Strang 0 sitzt, wo strand_position ihn erwartet")
	_equal(helix.pair_node(2).get_meta("base"), "A", "Base am Knoten gespeichert")
	var first := helix.strand_position(0, 0)
	var second := helix.strand_position(0, 1)
	_check(is_equal_approx(Vector2(first.x, first.z).length(), helix.radius), "Strang liegt auf dem Radius")
	_check(first.distance_to(second) > helix.radius, "Stränge liegen sich gegenüber")
	_check(is_equal_approx(helix.pair_center(0).y, -helix.pair_center(34).y), "Helix ist zentriert")
	_check(is_equal_approx(helix.helix_length(), 34 * helix.rise), "Länge passt zu Anzahl und Abstand")
	var rotation_before := helix.quaternion
	await _frames(5)
	_check(not helix.quaternion.is_equal_approx(rotation_before), "Helix dreht sich von selbst")
	await _shot("demo")

	print("Bedienung")
	ui.auto_rotate_toggled.emit(false)
	rotation_before = helix.quaternion
	await _frames(3)
	_check(helix.quaternion.is_equal_approx(rotation_before), "Eigendrehung lässt sich abschalten")
	ui.letters_toggled.emit(false)
	var label: Label3D = helix.letter(0, 0)
	_check(not label.visible, "Buchstaben lassen sich ausblenden")
	ui.letters_toggled.emit(true)
	_check(label.visible, "Buchstaben lassen sich wieder einblenden")
	ui.example_selected.emit(1)
	await _frames(8)
	_equal(helix.pair_count(), 93, "Beta-Globin-Anfang: 93 Basenpaare")
	_equal(helix.get_child_count(), 93, "alte Basenpaare sind entfernt")
	_equal(ui._example_picker.selected, 1, "Auswahlliste zeigt die gewählte Sequenz")
	await _shot("beta_globin")

	print("Kamera")
	var distance_before := rig.distance
	_push_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _frames(1)
	_check(rig.distance < distance_before, "Mausrad nach oben zoomt heran")
	_push_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_push_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(1)
	_check(rig.distance > distance_before, "Mausrad nach unten zoomt heraus")
	var orientation_before := rig.orientation
	_push_drag(MOUSE_BUTTON_MASK_LEFT, Vector2(60, 20))
	await _frames(1)
	_check(not rig.orientation.is_equal_approx(orientation_before), "Ziehen mit links dreht die Kamera")
	await _test_free_rotation(rig)
	_push_drag(MOUSE_BUTTON_MASK_RIGHT, Vector2(-400, 0))
	await _frames(1)
	_check(rig.position.x > 0.0, "Ziehen mit rechts verschiebt die Ansicht")
	_push_drag(MOUSE_BUTTON_MASK_RIGHT, Vector2(-100000, 0))
	await _frames(1)
	_check(rig.position.x <= rig.pan_limit + 0.001, "Verschieben endet am Rand der Helix")
	await _shot("gedreht")
	await _test_pan_follows_mouse(rig)

	await _test_touch(rig)
	await _test_panels(main, ui)
	await _test_mutation_view(main, ui, helix, rig)
	await _test_expression(main, ui, rig)
	await _test_replication(main, ui, helix)
	await _test_window_sizes(main, ui, rig)
	await _test_fullscreen(main, ui)

	print("\n%d bestanden, %d fehlgeschlagen" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## Prüft die Bedienung mit Fingern: einer dreht, zwei zoomen und verschieben.
func _test_touch(rig: OrbitCamera) -> void:
	print("Touch")
	rig.reset_view()
	await _frames(1)
	var spot := _free_spot()
	var left := spot + Vector2(-60, 0)
	var right := spot + Vector2(60, 0)

	# Ein Finger: Der Browser meldet ihn zusätzlich als Mausbewegung.
	_push_touch(0, left, true)
	var orientation := rig.orientation
	_push_drag(MOUSE_BUTTON_MASK_LEFT, Vector2(40, 10))
	_check(not rig.orientation.is_equal_approx(orientation), "ein Finger dreht die Ansicht")

	# Zweiter Finger dazu: Auseinanderziehen zoomt heran.
	_push_touch(1, right, true)
	orientation = rig.orientation
	var distance := rig.distance
	_push_touch_drag(1, right, Vector2(60, 0))
	_check(rig.distance < distance, "zwei Finger auseinander: zoomt heran")
	_push_drag(MOUSE_BUTTON_MASK_LEFT, Vector2(40, 10))
	_check(rig.orientation.is_equal_approx(orientation), "mit zwei Fingern dreht sich nichts")
	distance = rig.distance
	_push_touch_drag(1, right + Vector2(60, 0), Vector2(-90, 0))
	_check(rig.distance > distance, "zwei Finger zusammen: zoomt heraus")

	# Beide Finger in dieselbe Richtung: verschieben ohne Zoom.
	var position := rig.position
	distance = rig.distance
	_push_touch_drag(0, left, Vector2(0, 40))
	_push_touch_drag(1, right + Vector2(-30, 0), Vector2(0, 40))
	_check(rig.position.y > position.y + 0.01, "zwei Finger nach unten: Ansicht wandert mit")
	_check(absf(rig.distance - distance) < distance * 0.05, "gemeinsames Schieben zoomt kaum")

	_push_touch(1, right, false)
	_push_touch(0, left, false)
	orientation = rig.orientation
	_push_drag(MOUSE_BUTTON_MASK_LEFT, Vector2(40, 10))
	_check(not rig.orientation.is_equal_approx(orientation), "nach dem Loslassen dreht ein Finger wieder")
	rig.reset_view()
	await _frames(1)


func _push_touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event)


func _push_touch_drag(index: int, from: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = from + relative
	event.relative = relative
	root.push_input(event)


## Prüft die Felder „Info“ und „Anzeige“, das Menü und das Ausblenden
## der Codons.
func _test_panels(main: Node3D, ui: SimulatorUI) -> void:
	print("Felder der Oberfläche")
	_check(not ui._info_panel.visible and not ui._display_panel.visible, "Info und Anzeige sind anfangs geschlossen")
	ui._info_button.toggled.emit(true)
	await _frames(8)
	_check(ui._info_panel.visible, "Info öffnet sich")
	var view := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(0.5)
	_check(view.encloses(ui._info_panel.get_global_rect()), "Info-Feld liegt im Bild")
	_check(not ui._info_panel.get_global_rect().intersects(ui._bottom_panel.get_global_rect()), "Info-Feld überdeckt die untere Leiste nicht")
	_check(ui._mode_note.text.contains("Mutation"), "Info erklärt die aktuelle Ansicht")
	ui._display_button.toggled.emit(true)
	await _frames(8)
	_check(ui._display_panel.visible and not ui._info_panel.visible, "Anzeige öffnet sich und schließt Info")
	_check(not ui._info_button.button_pressed, "Knopf Info ist nicht mehr gedrückt")
	ui._display_button.toggled.emit(false)
	await _frames(4)
	_check(not ui._display_panel.visible, "Anzeige schließt sich wieder")

	var popup: PopupMenu = ui._mutation_menu.get_popup()
	_equal(popup.item_count, 7, "Menü: sechs Mutationen und eine Trennlinie")
	var before: int = main.history.size()
	popup.id_pressed.emit(0)
	_equal(main.history.size(), before + 1, "Menüeintrag löst eine Mutation aus")
	_equal(main.history.back().kind, Mutator.Kind.SUBSTITUTION, "erster Eintrag ist der Basentausch")
	popup.id_pressed.emit(4)
	_equal(main.history.back().kind, Mutator.Kind.DUPLICATION, "fünfter Eintrag verdoppelt einen Abschnitt")
	main.reset_sequence()

	await _frames(8)
	var height_before := ui._bottom_panel.size.y
	ui._codon_toggle.pressed.emit()
	await _frames(8)
	_check(not ui._codon_scroll.visible and ui._bottom_panel.size.y < height_before, "Codons ausblenden macht die untere Leiste kleiner")
	ui._codon_toggle.pressed.emit()
	await _frames(8)
	_check(ui._codon_scroll.visible, "Codons lassen sich wieder zeigen")


## Prüft die Ansicht „Mutation“: Krankheiten, zufällige Mutationen,
## Markierungen, Rückgängig und die Texte in der unteren Leiste.
func _test_mutation_view(main: Node3D, ui: SimulatorUI, helix: HelixBuilder, rig: OrbitCamera) -> void:
	print("Ansicht Mutation")
	main.rng.seed = 2024
	main.show_example(1)
	await _frames(8)
	_equal(ui._example_picker.item_count, 9, "Auswahlliste zeigt alle neun Einträge")
	_check(ui._disease_button.visible, "Sichelzellanämie: Knopf für die Krankheits-Mutation sichtbar")
	_check(ui._undo_button.disabled, "ohne Mutation ist Rückgängig gesperrt")
	_check(not ui._before_flow.visible, "ohne Mutation keine Vorher-Reihe")
	ui.disease_requested.emit()
	await create_timer(0.9).timeout
	_equal(main.sequence.bases.substr(18, 3), "GTG", "Krankheits-Mutation: GAG wird GTG")
	_equal(main.history.size(), 1, "eine Mutation im Verlauf")
	_equal(helix.mark_count(), 1, "veränderte Stelle ist an der Helix markiert")
	_equal(helix.letter(19, 0).text, "T", "Helix zeigt die neue Base")
	_equal(helix.letter(19, 1).text, "A", "Gegenstrang passt zur neuen Base")
	_equal(ui._result_title.text, "Sichelzellanämie: Missense-Mutation", "Überschrift nennt Krankheit und Typ")
	_check(ui._result_text.text.contains("Glutaminsäure wird zu Valin"), "Text nennt den Tausch im Protein")
	_check(ui._result_small.text.contains("sichelförmig"), "kleiner Text erklärt die Folge")
	_check(ui._before_flow.visible, "Vorher-Reihe erscheint")
	_check(not ui._undo_button.disabled, "Rückgängig ist frei")
	var mutation_x: float = helix.to_global(helix.pair_center(19)).x
	_check(absf(rig.position.x - clampf(mutation_x, -rig.pan_limit, rig.pan_limit)) < 0.05, "Kamera fährt zur Mutation")
	ui.undo_requested.emit()
	await _frames(4)
	_equal(main.sequence.bases, main.original.bases, "Rückgängig stellt die Ausgangssequenz wieder her")
	_equal(helix.mark_count(), 0, "Markierung ist weg")

	main.show_example(6)
	_check(not ui._disease_button.visible == false, "Mukoviszidose: Knopf sichtbar")
	main.trigger_disease()
	await _frames(4)
	_equal(helix.pair_count(), 63, "ΔF508: drei Basenpaare weniger")
	_equal(helix.mark_count(), 1, "ΔF508: Nahtstelle markiert")
	_check(ui._result_text.text.contains("Aminosäure 508 fehlt (Phenylalanin)"), "ΔF508: Text nennt Phenylalanin 508")
	main.show_example(7)
	main.trigger_disease()
	await _frames(4)
	_equal(helix.pair_count(), 195, "Huntington: 69 Basenpaare mehr")
	main.show_example(0)
	_check(not ui._disease_button.visible, "Demo-Gen: kein Krankheits-Knopf")

	var actions := ["swap", "insert", "delete", "duplicate", "invert", "segment_delete"]
	var consistent := true
	for round in 5:
		for action: String in actions:
			var size_before: int = main.history.size()
			ui.mutation_requested.emit(action)
			if main.history.size() != size_before + 1:
				consistent = false
			if helix.pair_count() != main.sequence.length() or not DnaSequence.is_valid(main.sequence.bases):
				consistent = false
			if helix.mark_count() != 1:
				consistent = false
	await _frames(4)
	_check(consistent, "30 zufällige Mutationen: Helix, Sequenz und Markierung bleiben stimmig")
	_check(ui._result_text.text.contains("Das war Mutation 30"), "Text zählt die Mutationen mit")
	_check(ui._result_small.text.begins_with("Typische Ursache"), "kleiner Text nennt eine typische Ursache")
	ui.reset_requested.emit()
	await _frames(4)
	_equal(main.sequence.bases, main.original.bases, "Zurücksetzen stellt die Ausgangssequenz wieder her")
	_equal(main.history.size(), 0, "Verlauf ist leer")
	_equal(ui._causes_label.text.count("\n\n"), 5, "Ursachen-Text hat sechs Abschnitte")


## Lässt eine Animation ohne Bildschirm bis zum Ende laufen.
func _run_stage(stage: Node, step: float = 0.05, limit: int = 20000) -> void:
	for i in limit:
		if stage.is_done():
			return
		stage.advance(step)


## Prüft die Animation „Vom Gen zum Protein“.
func _test_expression(main: Node3D, ui: SimulatorUI, rig: OrbitCamera) -> void:
	print("Vom Gen zum Protein")
	var stage: ExpressionStage = main.expression
	var statuses: Array[String] = []
	stage.status_changed.connect(func(text: String) -> void: statuses.append(text))
	main.show_example(0)
	ui.mode_selected.emit(SimulatorUI.Mode.EXPRESSION)
	await _frames(8)
	_equal(main.mode, SimulatorUI.Mode.EXPRESSION, "Ansicht gewechselt")
	_check(ui._playback_box.visible and not ui._mode_boxes[0].visible, "Bedienfeld zeigt Start und Tempo statt der Mutations-Knöpfe")
	_equal(stage.phase, ExpressionStage.Phase.IDLE, "Animation wartet auf Start")
	_equal(stage.shown_base_count(), 0, "noch keine mRNA")

	ui.play_requested.emit()
	_check(stage.playing, "Start-Knopf startet die Animation")
	_equal(ui._play_button.text, "Pause", "Knopf zeigt Pause")
	ui.play_requested.emit()
	_check(not stage.playing, "zweiter Klick pausiert")
	_equal(ui._play_button.text, "Start", "Knopf zeigt wieder Start")

	# Ab hier treibt der Test die Animation selbst an.
	var saw_codon := false
	stage.play()
	stage.playing = false
	# Mitten in der Transkription ist die Helix unter der Polymerase offen.
	for i in 30:
		stage.advance(0.05)
	var at_polymerase := int(stage._progress)
	_check(main.helix.opening(at_polymerase) > 0.9 and not main.helix.has_bonds(at_polymerase), "unter der Polymerase ist die Helix geöffnet")
	_check(is_zero_approx(main.helix.opening(0)) and main.helix.has_bonds(0), "hinter der Polymerase ist sie wieder geschlossen")
	_check(is_zero_approx(main.helix.opening(30)) and main.helix.has_bonds(30), "vor der Polymerase ist sie noch geschlossen")
	while stage.phase == ExpressionStage.Phase.TRANSCRIPTION:
		stage.advance(0.05)
	var closed := true
	for index in main.helix.pair_count():
		if not is_zero_approx(main.helix.opening(index)):
			closed = false
	_check(closed, "nach der Transkription ist die Helix überall geschlossen")
	_equal(stage.shown_base_count(), 35, "Transkription: alle 35 Basen abgeschrieben")
	_equal((stage._base_labels[2] as Label3D).text, "A", "mRNA: A bleibt A")
	_equal((stage._base_labels[3] as Label3D).text, "U", "mRNA: aus T wird U")
	_equal(stage.bead_count(), 0, "vor der Translation noch keine Aminosäure")
	for i in 20000:
		if stage.is_done():
			break
		stage.advance(0.05)
		if ui._active_codon >= 0:
			saw_codon = true
	_check(stage.is_done(), "Animation läuft bis zum Ende")
	_check(saw_codon, "Codon-Leiste zeigt das gerade gelesene Codon")
	_equal(ui._active_codon, -1, "am Ende ist kein Codon mehr hervorgehoben")
	var letters := ""
	for bead in stage._beads:
		letters += bead.get_meta("letter")
	_equal(letters, "MAIVMGR", "Kette entspricht dem Protein")
	_check(statuses.back().contains("Stopp-Codon UGA") and statuses.back().contains("7 Aminosäuren"), "Schlusstext nennt Stopp-Codon und Länge")
	_check(statuses.has("Codon AUG steht für Methionin (Aminosäure 1, unpolar, wasserscheu)."), "Text erklärt jedes Codon")
	_check(ui._result_text.text.contains("Stopp-Codon UGA"), "untere Leiste zeigt den Status")
	_equal(ui._play_button.text, "Noch einmal", "Knopf bietet Wiederholung an")
	ui.restart_requested.emit()
	await _frames(4)
	_equal(main.expression.phase, ExpressionStage.Phase.IDLE, "Von vorn setzt die Animation zurück")
	_equal(main.expression.shown_base_count(), 0, "mRNA ist wieder leer")

	# Ausschnitt ohne Stopp-Codon
	main.show_example(1)
	await _frames(4)
	stage.play()
	stage.playing = false
	_run_stage(stage)
	_equal(stage.bead_count(), 31, "Beta-Globin-Anfang: 31 Aminosäuren")
	_check(statuses.back().contains("ohne Stopp-Codon"), "Ausschnitt: Text erklärt das fehlende Stopp-Codon")

	# Ausschnitt mit festem Lesebeginn und echter Nummerierung
	main.show_example(6)
	await _frames(4)
	stage.play()
	stage.playing = false
	_run_stage(stage)
	_equal(stage.bead_count(), 22, "CFTR-Ausschnitt: 22 Aminosäuren")
	_check(statuses.has("Codon CCU steht für Prolin (Aminosäure 499, unpolar, wasserscheu)."), "CFTR: Nummerierung beginnt bei 499")

	# Eine Mutation aus der Ansicht „Mutation“ wirkt sich hier aus.
	main.set_mode(SimulatorUI.Mode.MUTATION)
	main.show_example(1)
	main.trigger_disease()
	main.set_mode(SimulatorUI.Mode.EXPRESSION)
	await _frames(4)
	stage.play()
	stage.playing = false
	_run_stage(stage)
	_equal(stage._beads[6].get_meta("letter"), "V", "mutierte Sequenz: an Stelle 7 entsteht Valin")
	main.set_mode(SimulatorUI.Mode.MUTATION)
	main.reset_sequence()

	# Sequenz ohne Start-Codon
	stage.setup(DnaSequence.new("CCCGGGTTTAAA"))
	stage.play()
	stage.playing = false
	_run_stage(stage)
	_equal(stage.bead_count(), 0, "ohne Start-Codon entsteht kein Protein")
	_check(statuses.back().contains("kein Start-Codon AUG"), "Text erklärt den fehlenden Start")
	stage.clear()

	# Die Kamera begleitet die Animation, bis der Nutzer selbst verschiebt.
	main.show_example(4)
	main.set_mode(SimulatorUI.Mode.EXPRESSION)
	await _frames(8)
	ui.play_requested.emit()
	await _frames(30)
	_check(rig.position.x < -1.0, "Kamera folgt der Polymerase an den Anfang")
	_push_drag(MOUSE_BUTTON_MASK_RIGHT, Vector2(-30, 0))
	await _frames(2)
	var parked := rig.position.x
	await _frames(10)
	_check(is_equal_approx(rig.position.x, parked), "nach eigenem Verschieben bleibt die Kamera stehen")
	main.set_mode(SimulatorUI.Mode.MUTATION)
	await _frames(4)


## Prüft die Animation der Replikation mit und ohne Fehler.
func _test_replication(main: Node3D, ui: SimulatorUI, helix: HelixBuilder) -> void:
	print("Replikation")
	var stage: ReplicationStage = main.replication
	var statuses: Array[String] = []
	stage.status_changed.connect(func(text: String) -> void: statuses.append(text))
	main.show_example(0)
	ui.mode_selected.emit(SimulatorUI.Mode.REPLICATION)
	await _frames(8)
	_check(not helix.visible, "die Haupt-Helix macht Platz")
	_check(ui._mode_boxes[2].visible, "Bedienfeld zeigt Fehlerrate und Korrekturlesen")
	var first: String = main.sequence.bases
	var second: String = main.sequence.complement_strand()
	var lagging := stage.daughter(ReplicationStage.LAGGING_COPY)
	var leading := stage.daughter(ReplicationStage.LEADING_COPY)

	# Vor dem Start: Die beiden alten Stränge bilden zusammen die Ausgangs-DNA.
	_check(lagging.is_half_visible(0, 0) and not lagging.is_half_visible(0, 1), "Kopie 1 zeigt anfangs nur ihren alten Strang")
	_check(leading.is_half_visible(0, 1) and not leading.is_half_visible(0, 0), "Kopie 2 zeigt anfangs nur ihren alten Strang")
	_check(lagging.has_bonds(0) and lagging.has_bonds(34), "die Ausgangs-DNA hat ihre Wasserstoffbrücken")
	_equal(stage.built_count(), 0, "noch nichts kopiert")

	# Halb kopiert: die Gabel
	stage.advance(15.4 / ReplicationStage.PAIRS_PER_SECOND)
	_equal(stage.opened_count(), 15, "nach 15 Schritten hat die Helikase 15 Basenpaare geöffnet")
	_check(not lagging.has_bonds(14) and lagging.has_bonds(15), "hinter der Helikase sind die Brücken gelöst, davor nicht")
	var far: float = lagging.pair_node(0).global_position.y
	var near: float = lagging.pair_node(14).global_position.y
	_check(far > 2.0 and near < 0.3, "hinter der Gabel laufen die Stränge auseinander")
	_check(leading.pair_node(0).global_position.y < -2.0, "Kopie 2 läuft nach unten")
	_check(absf(leading.pair_node(20).global_position.y) < 0.001, "vor der Helikase liegt alles auf der Achse")

	# Leitstrang: durchgehend bis kurz hinter die Helikase
	var leading_built := 0
	for index in first.length():
		if stage.is_built(ReplicationStage.LEADING_COPY, index):
			leading_built += 1
	_equal(leading_built, 13, "Leitstrang: lückenlos gebaut bis 3 Basenpaare hinter der Helikase")
	_check(stage.is_built(ReplicationStage.LEADING_COPY, 12) and not stage.is_built(ReplicationStage.LEADING_COPY, 13), "Leitstrang endet an der Polymerase")
	_check(leading.is_half_visible(5, 0) and leading.has_bonds(5), "neues Nukleotid ist eingebaut und gepaart")
	# Folgestrang: das erste Fragment (0 bis 7) ist fertig, das zweite noch nicht begonnen
	_check(stage.is_built(ReplicationStage.LAGGING_COPY, 0) and stage.is_built(ReplicationStage.LAGGING_COPY, 7), "Folgestrang: erstes Fragment ist gebaut")
	_check(not stage.is_built(ReplicationStage.LAGGING_COPY, 8), "Folgestrang: zweites Fragment wartet noch")
	_check(stage._build_time(0, 7) < stage._build_time(0, 0), "Folgestrang: Die Polymerase arbeitet rückwärts")
	_check(stage._build_time(1, 0) < stage._build_time(1, 7), "Leitstrang: Die Polymerase arbeitet vorwärts")
	_equal(ui._stats_label.text.get_slice("\n", 0), "Kopierte Basen: %d" % stage.built_count(), "Zähler läuft mit")
	_check(statuses.any(func(text: String) -> bool: return text.contains("Okazaki")), "Text erklärt die Okazaki-Fragmente")

	# Fehlerfrei bis zum Ende
	_run_stage(stage)
	_check(stage.is_done(), "Replikation läuft bis zum Ende")
	_equal(stage.error_count(), 0, "bei Fehlerrate 0 passiert kein Fehler")
	_equal(stage.built_count(), first.length() * 2, "jede Base beider Kopien ist eingebaut")
	var identical := true
	for copy in 2:
		for index in first.length():
			var daughter := stage.daughter(copy)
			if daughter.letter(index, 0).text != first[index] or daughter.letter(index, 1).text != second[index]:
				identical = false
			if not daughter.is_half_visible(index, 0) or not daughter.is_half_visible(index, 1) or not daughter.has_bonds(index):
				identical = false
	_check(identical, "beide Kopien sind vollständig, richtig gepaart und gleichen dem Original")
	_check(is_equal_approx(lagging.pair_node(34).global_position.y, ReplicationStage.SEPARATION), "am Ende sind die Kopien ganz getrennt")
	_check(statuses.back().contains("zwei identische Kopien"), "Schlusstext: identische Kopien")
	_check(not ui._adopt_button.visible, "ohne Fehler kein Knopf zum Übernehmen")
	_equal(ui._play_button.text, "Noch einmal", "Knopf bietet Wiederholung an")

	# Regler der Oberfläche
	ui.error_rate_changed.emit(0.2)
	ui.proofreading_toggled.emit(false)
	_check(is_equal_approx(stage.error_rate, 0.2) and not stage.proofreading, "Regler stellen Fehlerrate und Korrekturlesen ein")

	# Mit Fehlern, ohne Korrekturlesen
	stage.rng.seed = 4711
	stage.restart()
	_run_stage(stage)
	var errors := stage.remaining_errors()
	_check(stage.error_count() > 3, "bei 20 %% Fehlerrate passieren Fehler (%d)" % stage.error_count())
	_equal(errors.size(), stage.error_count(), "ohne Korrekturlesen bleiben alle Fehler")
	_equal(stage.repaired_count(), 0, "ohne Korrekturlesen wird nichts behoben")
	var plausible := true
	for error: Dictionary in errors:
		var index: int = error["index"]
		var daughter := stage.daughter(error["daughter"])
		if daughter.has_bonds(index):
			plausible = false
		if error["daughter"] == 0:
			# Kopie 1: Strang 0 ist alt und richtig, Strang 1 trägt den Fehler.
			if daughter.letter(index, 0).text != first[index] or daughter.letter(index, 1).text == second[index]:
				plausible = false
			if DnaSequence.complement_of(daughter.letter(index, 1).text) != error["coding_base"]:
				plausible = false
		else:
			if daughter.letter(index, 1).text != second[index] or daughter.letter(index, 0).text == first[index]:
				plausible = false
			if daughter.letter(index, 0).text != error["coding_base"]:
				plausible = false
	_check(plausible, "Fehler stehen nur im neuen Strang, ohne Wasserstoffbrücken, und ergeben die gemeldete Mutation")
	_equal(lagging_marks(stage), errors.size(), "jeder gebliebene Fehler ist markiert")
	_check(statuses.back().contains("sind geblieben"), "Schlusstext nennt die gebliebenen Fehler")
	_check(ui._adopt_button.visible, "Knopf zum Übernehmen erscheint")

	# Gebliebene Fehler als Mutation ansehen
	var copy: int = errors[0]["daughter"]
	var expected: String = first
	for error: Dictionary in errors:
		if error["daughter"] == copy:
			expected = expected.substr(0, error["index"]) + error["coding_base"] + expected.substr(error["index"] + 1)
	ui.adopt_errors_requested.emit()
	await _frames(6)
	_equal(main.mode, SimulatorUI.Mode.MUTATION, "Übernehmen wechselt zur Ansicht Mutation")
	_equal(main.sequence.bases, expected, "die Fehler einer Kopie stehen jetzt in der Sequenz")
	_check(main.history.size() >= 1 and helix.visible, "Mutationen sind im Verlauf, die Helix ist zurück")
	main.reset_sequence()

	# Mit Korrekturlesen
	main.set_mode(SimulatorUI.Mode.REPLICATION)
	await _frames(4)
	stage.error_rate = 0.2
	stage.proofreading = true
	stage.rng.seed = 99
	stage.restart()
	_run_stage(stage)
	_check(stage.repaired_count() > 0, "Korrekturlesen behebt Fehler (%d von %d)" % [stage.repaired_count(), stage.error_count()])
	_equal(stage.repaired_count() + stage.remaining_errors().size(), stage.error_count(), "behoben plus geblieben ergibt alle Fehler")
	var wrong_letters := 0
	for check_copy in 2:
		for index in first.length():
			var daughter := stage.daughter(check_copy)
			if daughter.letter(index, 0).text != first[index] or daughter.letter(index, 1).text != second[index]:
				wrong_letters += 1
	_equal(wrong_letters, stage.remaining_errors().size(), "nur die gebliebenen Fehler stehen noch falsch da")
	_equal(lagging_marks(stage), stage.remaining_errors().size(), "behobene Fehler verlieren ihre Markierung")

	# Ein großer Zeitsprung darf nichts auslassen.
	stage.error_rate = 0.0
	stage.restart()
	stage.advance(1000.0)
	stage.advance(0.1)
	_check(stage.is_done() and stage.built_count() == first.length() * 2, "auch ein großer Zeitsprung baut alles ein")
	# Nach restart() gibt es neue Kopien, die alten Verweise sind ungültig.
	var apart := true
	for index in first.length():
		if not is_equal_approx(stage.daughter(0).pair_node(index).global_position.y, ReplicationStage.SEPARATION):
			apart = false
		if not is_equal_approx(stage.daughter(1).pair_node(index).global_position.y, -ReplicationStage.SEPARATION):
			apart = false
	_check(apart, "und trennt die Kopien vollständig")

	ui.mode_selected.emit(SimulatorUI.Mode.MUTATION)
	await _frames(6)
	_check(helix.visible and stage.get_child_count() == 0, "zurück in der Ansicht Mutation ist die Bühne leer")


## Zahl der Markierungen an beiden Kopien zusammen.
func lagging_marks(stage: ReplicationStage) -> int:
	return stage.daughter(0).mark_count() + stage.daughter(1).mark_count()


## Prüft F11, Alt+Eingabe, Esc und den Vollbild-Knopf. Ob das Fenster
## wirklich ins Vollbild geht, hängt von der Umgebung ab: Ohne echten
## Bildschirm muss stattdessen der Hinweis erscheinen.
func _test_fullscreen(main: Node3D, ui: SimulatorUI) -> void:
	print("Vollbild")
	var can_fullscreen := await _toggle_and_report(main, ui, "F11", func() -> void: _push_key(KEY_F11))
	if can_fullscreen:
		_check(main.is_fullscreen(), "F11 schaltet ins Vollbild")
		_equal(ui._fullscreen_button.text, "Vollbild verlassen (F11)", "Knopf zeigt den Rückweg")
		_push_key(KEY_ESCAPE)
		await _frames(8)
		_check(not main.is_fullscreen(), "Esc verlässt das Vollbild")
		_push_key(KEY_ENTER, true)
		await _frames(8)
		_check(main.is_fullscreen(), "Alt+Eingabe schaltet ins Vollbild")
		ui.fullscreen_requested.emit()
		await _frames(8)
		_check(not main.is_fullscreen(), "Knopf schaltet zurück ins Fenster")
		_equal(ui._fullscreen_button.text, "Vollbild (F11)", "Knopf zeigt wieder Vollbild")
	else:
		print("  (kein Vollbild in dieser Umgebung, geprüft wird der Hinweis)")
		_check(ui._notice_panel.visible, "ohne Vollbild erscheint ein Hinweis")
		await _toggle_and_report(main, ui, "Knopf", func() -> void: ui.fullscreen_requested.emit())
		await _toggle_and_report(main, ui, "Alt+Eingabe", func() -> void: _push_key(KEY_ENTER, true))
	# F11 muss auch ankommen, wenn ein Bedienelement den Fokus hat.
	ui._scale_slider.grab_focus()
	await _toggle_and_report(main, ui, "F11 mit Fokus auf dem Regler", func() -> void: _push_key(KEY_F11))
	if main.is_fullscreen():
		main.toggle_fullscreen()
		await _frames(8)


## Löst einen Wechsel aus und prüft, dass er bei der Hauptszene ankommt.
## Gibt zurück, ob das Fenster danach im Vollbild ist.
func _toggle_and_report(main: Node3D, ui: SimulatorUI, label: String, action: Callable) -> bool:
	var was_fullscreen: bool = main.is_fullscreen()
	ui._notice_panel.visible = false
	action.call()
	await _frames(8)
	var reacted: bool = main.is_fullscreen() != was_fullscreen or ui._notice_panel.visible
	_check(reacted, "%s löst den Wechsel aus" % label)
	return main.is_fullscreen()


func _push_key(keycode: Key, alt: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.alt_pressed = alt
	event.pressed = true
	root.push_input(event)


## Prüft, dass sich die Ansicht in jede Richtung endlos drehen lässt.
func _test_free_rotation(rig: OrbitCamera) -> void:
	print("Freie Drehung")
	var directions := {
		"nach oben": Vector2(0, -40),
		"nach unten": Vector2(0, 40),
		"nach links": Vector2(-40, 0),
		"nach rechts": Vector2(40, 0),
		"schräg": Vector2(29, -31),
	}
	# Die Maus zählt in Fensterpixeln, die Kamera in Einheiten der Oberfläche.
	var pixel_scale := root.content_scale_factor
	for label: String in directions:
		rig.reset_view()
		var stuck := false
		var total_degrees := 0.0
		# 500 Schritte ergeben mehrere volle Umdrehungen.
		for step in 500:
			var before := rig.orientation
			_push_drag(MOUSE_BUTTON_MASK_LEFT, directions[label])
			var turned := rad_to_deg(before.angle_to(rig.orientation))
			total_degrees += turned
			if turned < 1.0:
				stuck = true
		_check(not stuck, "%s: kein Anschlag in 500 Schritten (%d Umdrehungen)" % [label, roundi(total_degrees / 360.0)])
		_check(rig.orientation.is_normalized(), "%s: Drehung bleibt sauber" % label)
	# Eine volle Umdrehung führt genau zum Ausgangspunkt zurück.
	rig.reset_view()
	var start := rig.orientation
	var one_degree := pixel_scale / rig.rotate_speed
	for step in 360:
		_push_drag(MOUSE_BUTTON_MASK_LEFT, Vector2(0, -one_degree))
	_check(rad_to_deg(start.angle_to(rig.orientation)) < 0.5, "360 Grad über Kopf enden am Ausgangspunkt")
	rig.reset_view()
	await _frames(1)


## Prüft, dass das Verschieben der Maus folgt, egal wie die Kamera steht.
func _test_pan_follows_mouse(rig: OrbitCamera) -> void:
	print("Verschieben")
	var views := {
		"von vorn": Vector2(0, -12),
		"um 90 Grad gedreht": Vector2(90, -12),
		"von hinten": Vector2(180, 0),
		"schräg von oben": Vector2(-135, -60),
	}
	var drags := {"nach rechts": Vector2(120, 0), "nach oben": Vector2(0, -90), "schräg": Vector2(-70, 50)}
	for view_label: String in views:
		for drag_label: String in drags:
			rig.reset_view()
			rig.set_view_angles(views[view_label].x, views[view_label].y)
			await _frames(1)
			var before := rig.camera.unproject_position(Vector3.ZERO)
			_push_drag(MOUSE_BUTTON_MASK_RIGHT, drags[drag_label])
			await _frames(1)
			var moved := rig.camera.unproject_position(Vector3.ZERO) - before
			# Die Maus zählt in Fensterpixeln, das Bild in Einheiten der
			# Oberfläche. Der Maßstab der Oberfläche rechnet beides um.
			var expected: Vector2 = drags[drag_label] / root.content_scale_factor
			_check(moved.distance_to(expected) < 2.0, "%s, %s: Bild folgt der Maus" % [view_label, drag_label])
	rig.reset_view()
	rig.set_view_angles(90.0, 0.0)
	_push_drag(MOUSE_BUTTON_MASK_RIGHT, Vector2(100000, 0))
	await _frames(1)
	_check(Vector2(rig.position.y, rig.position.z).length() <= rig.side_limit + 0.001, "Verschieben quer zur Helix ist begrenzt")
	_push_key(KEY_R)
	await _frames(1)
	var start := Quaternion.from_euler(Vector3(deg_to_rad(rig.start_pitch_degrees), deg_to_rad(rig.start_yaw_degrees), 0.0))
	_check(rig.position.is_zero_approx() and rig.orientation.is_equal_approx(start), "Taste R setzt die Ansicht zurück")


## Prüft, dass sich Felder und Kamera an jede Fenstergröße anpassen.
func _test_window_sizes(main: Node3D, ui: SimulatorUI, rig: OrbitCamera) -> void:
	print("Fenstergrößen")
	var saved_scale: float = main.ui_scale
	main.set_ui_scale(1.0)
	main.show_example(0)
	var sizes := {
		"1080p": Vector2i(1920, 1080),
		"1440p": Vector2i(2560, 1440),
		"ultrawide": Vector2i(3440, 1440),
		"quadrat": Vector2i(1000, 1000),
		"hochformat": Vector2i(720, 1280),
		"klein": Vector2i(800, 600),
		"winzig": Vector2i(480, 360),
	}
	var widths := {}
	for label: String in sizes:
		root.size = sizes[label]
		main.show_example(0)
		await _frames(12)
		await _check_layout(label, ui, rig)
		widths[label] = rig.view_area.size.x / root.get_visible_rect().size.x
		await _shot("fenster_" + label)
	_check(widths["ultrawide"] > widths["1440p"], "Ultrawide: die 3D-Ansicht bekommt einen größeren Anteil der Breite")
	_check(is_equal_approx(widths["hochformat"], 1.0), "Hochformat: die Helix nutzt die volle Breite unter dem Bedienfeld")
	root.size = Vector2i(1920, 1080)
	await _frames(12)
	_check(is_equal_approx(root.content_scale_factor, 1.35), "1080p zeigt die Oberfläche 1,35-fach")
	_check(not ui.is_collapsed(), "breites Fenster: Bedienfeld ausgeklappt")

	# Lange Sequenz in einem kleinen Fenster: Die Felder müssen scrollen
	# statt aus dem Bild zu wachsen.
	root.size = Vector2i(800, 600)
	main.show_example(1)
	await _frames(12)
	await _check_layout("klein, lange Sequenz", ui, rig)
	await _shot("fenster_klein_lang")

	for stage_mode: int in [SimulatorUI.Mode.EXPRESSION, SimulatorUI.Mode.REPLICATION]:
		main.set_mode(stage_mode)
		for label: String in ["1080p", "klein", "hochformat"]:
			root.size = sizes[label]
			await _frames(14)
			await _check_layout("%s, %s" % [SimulatorUI.MODE_NAMES[stage_mode], label], ui, rig, false)
	main.set_mode(SimulatorUI.Mode.MUTATION)
	main.show_example(0)

	print("Größe der Oberfläche")
	root.size = Vector2i(1920, 1080)
	main.show_example(0)
	await _frames(12)
	var view_before := root.get_visible_rect().size
	ui.ui_scale_changed.emit(1.5)
	await _frames(12)
	_check(is_equal_approx(main.ui_scale, 1.5), "Regler setzt die Größe")
	_check(root.get_visible_rect().size.x < view_before.x, "größere Oberfläche belegt mehr vom Fenster")
	await _check_layout("1080p bei 150 %", ui, rig)
	await _shot("groesse_150")
	ui.ui_scale_changed.emit(2.0)
	await _frames(12)
	await _check_layout("1080p bei 200 %", ui, rig)
	ui.ui_scale_changed.emit(0.6)
	await _frames(12)
	await _check_layout("1080p bei 60 %", ui, rig)
	await _shot("groesse_60")
	var config := ConfigFile.new()
	config.load("user://einstellungen.cfg")
	_check(is_equal_approx(config.get_value("oberflaeche", "groesse", 0.0), 0.6), "Größe wird gespeichert")
	main.set_ui_scale(saved_scale)

	print("Einklappen")
	root.size = Vector2i(1280, 720)
	await _frames(12)
	ui.set_collapsed(true)
	await _frames(8)
	_check(is_equal_approx(rig.view_area.size.x, root.get_visible_rect().size.x), "eingeklappt: volle Breite für die Helix")
	await _shot("eingeklappt")
	ui.set_collapsed(false)
	await _frames(8)
	_check(rig.view_area.position.x > 100.0, "ausgeklappt: Helix rückt neben das Feld")


func _check_layout(label: String, ui: SimulatorUI, rig: OrbitCamera, single_helix: bool = true) -> void:
	var view := root.get_visible_rect().size
	var side: Control = ui._side_panel
	var bottom: Control = ui._bottom_panel
	var inside := Rect2(Vector2.ZERO, view).grow(0.5)
	_check(inside.encloses(side.get_global_rect()), "%s: Bedienfeld liegt im Bild" % label)
	_check(inside.encloses(bottom.get_global_rect()), "%s: Codon-Leiste liegt im Bild" % label)
	_check(not side.get_global_rect().intersects(bottom.get_global_rect()), "%s: Felder überlappen nicht" % label)
	var free := rig.view_area
	_check(free.size.x >= 200.0 and free.size.y >= 60.0, "%s: Platz für die Helix (%d x %d)" % [label, free.size.x, free.size.y])
	# Die Mitte der Helix muss in der Mitte der freien Fläche erscheinen.
	var on_screen := rig.camera.unproject_position(rig.global_position)
	_check(on_screen.distance_to(free.get_center()) < 2.0, "%s: Helix sitzt in der Mitte der freien Fläche" % label)
	if not single_helix:
		return
	# Die Helix darf oben und unten nicht aus der freien Fläche ragen.
	var top := rig.camera.unproject_position(rig.global_position + rig.global_basis.y * 1.4)
	_check(top.y >= free.position.y - 1.0, "%s: Helix passt in die Höhe" % label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## Position rechts neben dem Bedienfeld, über der 3D-Ansicht.
func _free_spot() -> Vector2:
	var size := Vector2(root.size)
	return Vector2(size.x * 0.7, size.y * 0.4)


func _push_wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = _free_spot()
	event.global_position = event.position
	root.push_input(event)


func _push_drag(mask: int, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.button_mask = mask
	event.relative = relative
	event.position = _free_spot()
	event.global_position = event.position
	root.push_input(event)


func _shot(name: String) -> void:
	var directory := OS.get_environment("DNA_SHOT_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(directory.path_join(name + ".png"))


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("  ok      ", label)
	else:
		_failed += 1
		print("  FEHLER  ", label)


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (erwartet %s, erhalten %s)" % [label, expected, actual])
