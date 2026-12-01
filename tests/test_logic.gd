extends SceneTree
## Tests für den Logik-Kern, ohne Grafik.
##
## Start im Projektordner:
##   godot --headless --path . -s tests/test_logic.gd

const HBB := "ATGGTGCATCTGACTCCTGAGGAGAAGTCTGCCGTTACTGCCCTGTGGGGCAAGGTGAACGTGGATGAAGTTGGTGGTGAGGCCCTGGGCAGG"
const DEMO := "GCATGGCCATTGTAATGGGCCGCTGAAAGGGTGCC"

var _passed := 0
var _failed := 0


func _init() -> void:
	_test_codon_table()
	_test_sequence()
	_test_translation()
	_test_mutations()
	_test_random()
	_test_large_mutations()
	_test_protein_texts()
	_test_catalog()
	print("\n%d bestanden, %d fehlgeschlagen" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("  ok      ", label)
	else:
		_failed += 1
		print("  FEHLER  ", label)


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (erwartet %s, erhalten %s)" % [label, expected, actual])


func _test_codon_table() -> void:
	print("Codon-Tabelle")
	_equal(CodonTable.amino_for("ATG"), "M", "ATG ist Methionin")
	_equal(CodonTable.amino_for("GAG"), "E", "GAG ist Glutaminsäure")
	_equal(CodonTable.amino_for("GTG"), "V", "GTG ist Valin")
	_equal(CodonTable.amino_for("TGG"), "W", "TGG ist Tryptophan")
	_equal(CodonTable.amino_for("TTT"), "F", "TTT ist Phenylalanin")
	_equal(CodonTable.amino_for("GGG"), "G", "GGG ist Glycin")
	_check(CodonTable.is_stop("TAA") and CodonTable.is_stop("TAG") and CodonTable.is_stop("TGA"), "drei Stopp-Codons")
	_equal(CodonTable.amino_for("AT"), "", "zu kurzes Codon ist ungültig")
	_equal(CodonTable.amino_for("AXG"), "", "fremder Buchstabe ist ungültig")
	var codons := CodonTable.all_codons()
	_equal(codons.size(), 64, "64 Codons")
	var amino_set := {}
	var stops := 0
	for codon in codons:
		var letter := CodonTable.amino_for(codon)
		if letter == CodonTable.STOP:
			stops += 1
		else:
			amino_set[letter] = true
	_equal(amino_set.size(), 20, "20 Aminosäuren")
	_equal(stops, 3, "genau 3 Stopp-Codons")
	for letter: String in amino_set:
		_check(CodonTable.NAMES.has(letter), "Name für %s vorhanden" % letter)
	_equal(CodonTable.full_name("E"), "Glutaminsäure", "voller Name")
	_equal(CodonTable.short_name("*"), "Stopp", "Kürzel für Stopp")


func _test_sequence() -> void:
	print("Sequenz")
	_check(DnaSequence.is_valid("atg c\nGA"), "Kleinbuchstaben und Leerzeichen erlaubt")
	_check(not DnaSequence.is_valid("ATXG"), "fremde Buchstaben ungültig")
	_check(not DnaSequence.is_valid(""), "leerer Text ungültig")
	var sequence := DnaSequence.new("atg c\nGA")
	_equal(sequence.bases, "ATGCGA", "bereinigt")
	_equal(sequence.length(), 6, "Länge")
	_equal(sequence.complement_strand(), "TACGCT", "Gegenstrang")
	_equal(DnaSequence.new(sequence.complement_strand()).complement_strand(), "ATGCGA", "doppelter Gegenstrang ist das Original")


func _test_translation() -> void:
	print("Übersetzung")
	var hbb := DnaSequence.new(HBB)
	_equal(hbb.protein(), "MVHLTPEEKSAVTALWGKVNVDEVGGEALGR", "Beta-Globin-Anfang")
	var translation := hbb.translate()
	_equal(translation.start, 0, "Start bei 0")
	_equal(translation.stopped, false, "kein Stopp im Ausschnitt")
	_equal(translation.codons.size(), 31, "31 Codons")
	var demo := DnaSequence.new(DEMO).translate()
	_equal(demo.start, 2, "Demo: Start bei 2")
	_equal(demo.amino, "MAIVMGR", "Demo: Protein")
	_equal(demo.stopped, true, "Demo: Stopp gefunden")
	_equal(demo.end, 26, "Demo: Ende hinter dem Stopp-Codon")
	_equal(demo.codons.size(), 8, "Demo: 8 Codons mit Stopp")
	var none := DnaSequence.new("CCCGGGTTT").translate()
	_equal(none.start, -1, "ohne ATG kein Start")
	_equal(none.amino, "", "ohne ATG kein Protein")


func _test_mutations() -> void:
	print("Mutationen")
	var hbb := DnaSequence.new(HBB)

	# Sichelzell-Mutation: 7. Codon GAG wird zu GTG.
	var sickle := Mutator.substitute(hbb, 19, "T")
	_equal(sickle.old_base, "A", "Sichelzelle: alte Base A")
	_equal(sickle.after.bases.substr(18, 3), "GTG", "Sichelzelle: Codon GTG")
	_equal(sickle.before.protein()[6], "E", "Sichelzelle: vorher Glutaminsäure")
	_equal(sickle.after.protein()[6], "V", "Sichelzelle: nachher Valin")
	_equal(sickle.effect, Mutator.Effect.MISSENSE, "Sichelzelle: Missense")
	_equal(hbb.bases, HBB, "Original bleibt unverändert")
	_equal(sickle.describe(), "Position 20: A wird zu T", "Beschreibung")

	var silent := Mutator.substitute(hbb, 20, "A")
	_equal(silent.effect, Mutator.Effect.SILENT, "GAG zu GAA ist stumm")

	var nonsense := Mutator.substitute(hbb, 24, "T")
	_equal(nonsense.effect, Mutator.Effect.NONSENSE, "AAG zu TAG ist Nonsense")
	_equal(nonsense.after.protein(), "MVHLTPEE", "Nonsense: Protein bricht ab")

	var insertion := Mutator.insert(hbb, 10, "A")
	_equal(insertion.after.length(), 94, "Insertion: eine Base mehr")
	_equal(insertion.effect, Mutator.Effect.FRAMESHIFT, "Insertion verschiebt das Leseraster")

	var deletion := Mutator.delete(hbb, 10)
	_equal(deletion.after.length(), 92, "Deletion: eine Base weniger")
	_equal(deletion.old_base, "T", "Deletion: entfernte Base")
	_equal(deletion.effect, Mutator.Effect.FRAMESHIFT, "Deletion verschiebt das Leseraster")

	var start := Mutator.substitute(hbb, 1, "C")
	_equal(start.effect, Mutator.Effect.START_CHANGED, "ATG zu ACG verändert den Start")

	var demo := DnaSequence.new(DEMO)
	var stop_lost := Mutator.substitute(demo, 23, "C")
	_equal(stop_lost.effect, Mutator.Effect.STOP_LOST, "TGA zu CGA zerstört das Stopp-Codon")
	var outside := Mutator.substitute(demo, 30, "A")
	_equal(outside.effect, Mutator.Effect.NONE, "Tausch hinter dem Stopp bleibt ohne Wirkung")
	var outside_deletion := Mutator.delete(demo, 30)
	_equal(outside_deletion.effect, Mutator.Effect.NONE, "Deletion hinter dem Stopp bleibt ohne Wirkung")
	var upstream := Mutator.substitute(demo, 0, "T")
	_equal(upstream.effect, Mutator.Effect.NONE, "Tausch vor dem Start bleibt ohne Wirkung")

	for effect in Mutator.Effect.values():
		_check(not Mutator.effect_name(effect).is_empty(), "Name für Effekt %d" % effect)
		_check(not Mutator.effect_explanation(effect).is_empty(), "Erklärung für Effekt %d" % effect)


func _test_large_mutations() -> void:
	print("Größere Mutationen")
	var demo := DnaSequence.new(DEMO)
	# GC ATG GCC ATT GTA ATG GGC CGC TGA AAG GGT GCC

	var in_frame := Mutator.delete(demo, 8, 3)
	_equal(in_frame.old_text, "ATT", "Abschnitt löschen: entfernte Basen")
	_equal(in_frame.after.protein(), "MAVMGR", "drei Basen weg: eine Aminosäure fehlt")
	_equal(in_frame.effect, Mutator.Effect.INFRAME_DELETION, "drei Basen weg: Leseraster bleibt")
	_equal(in_frame.highlight_length, 0, "Deletion markiert nur die Nahtstelle")
	_equal(in_frame.describe(), "Position 9 bis 11: 3 Basen fallen weg (ATT)", "Beschreibung der Deletion")

	var shift := Mutator.delete(demo, 8, 4)
	_equal(shift.effect, Mutator.Effect.FRAMESHIFT, "vier Basen weg: Leseraster verschoben")

	var doubled := Mutator.duplicate_segment(demo, 5, 6)
	_equal(doubled.after.bases, "GCATGGCCATTGCCATTGTAATGGGCCGCTGAAAGGGTGCC", "Verdopplung: Kopie hinter dem Original")
	_equal(doubled.after.protein(), "MAIAIVMGR", "Verdopplung: zwei Aminosäuren doppelt")
	_equal(doubled.effect, Mutator.Effect.INFRAME_INSERTION, "sechs Basen dazu: Leseraster bleibt")
	_equal(doubled.highlight_start, 11, "Verdopplung: markiert die Kopie")
	_equal(doubled.highlight_length, 6, "Verdopplung: Länge der Kopie")
	_equal(doubled.describe(), "Position 6 bis 11 wird verdoppelt (6 Basen)", "Beschreibung der Verdopplung")
	_equal(Mutator.duplicate_segment(demo, 5, 4).effect, Mutator.Effect.FRAMESHIFT, "vier Basen verdoppelt: Leseraster verschoben")

	_equal(DnaSequence.reverse_complement("GCCATT"), "AATGGC", "Gegenstrang rückwärts")
	var inverted := Mutator.invert_segment(demo, 5, 6)
	_equal(inverted.after.bases, "GCATGAATGGCGTAATGGGCCGCTGAAAGGGTGCC", "Umkehrung: Abschnitt umgedreht")
	_equal(inverted.after.length(), demo.length(), "Umkehrung: Länge bleibt")
	_equal(inverted.after.protein(), "MNGVMGR", "Umkehrung: zwei Aminosäuren anders")
	_equal(inverted.effect, Mutator.Effect.MULTIPLE, "Umkehrung: mehrere Aminosäuren verändert")
	_equal(Mutator.invert_segment(inverted.after, 5, 6).after.bases, DEMO, "zweimal umdrehen ergibt das Original")
	# ATG GCC | TTA .. : umgedrehtes TAA ergibt ein Stopp-Codon
	var stop_by_inversion := Mutator.invert_segment(DnaSequence.new("ATGGCCTTAGGGTGA"), 6, 3)
	_equal(stop_by_inversion.after.bases, "ATGGCCTAAGGGTGA", "Umkehrung kann ein Stopp-Codon erzeugen")
	_equal(stop_by_inversion.effect, Mutator.Effect.NONSENSE, "Umkehrung mit neuem Stopp ist Nonsense")

	var repeat := Mutator.expand_repeat(DnaSequence.new("ATGCAGCAGCAGTGA"), 12, "CAG", 4)
	_equal(repeat.after.protein(), "MQQQQQQQ", "Wiederholung: vier Glutamin mehr")
	_equal(repeat.effect, Mutator.Effect.INFRAME_INSERTION, "Wiederholung: zusätzliche Aminosäuren")
	_equal(repeat.describe(), "Die Wiederholung CAG wird um 4 Einheiten länger", "Beschreibung der Wiederholung")

	var multi_insert := Mutator.insert(demo, 8, "TATC")
	_equal(multi_insert.after.length(), demo.length() + 4, "vier Basen eingefügt")
	_equal(multi_insert.effect, Mutator.Effect.FRAMESHIFT, "vier Basen dazu: Leseraster verschoben")

	# Ausschnitt mit festem Lesebeginn: kein ATG nötig
	var excerpt := DnaSequence.new("CCTGGCACCATT", 0, 499)
	_equal(excerpt.protein(), "PGTI", "fester Lesebeginn ohne Start-Codon")
	_equal(Mutator.substitute(excerpt, 3, "A").after.first_codon_number, 499, "Nummer der ersten Aminosäure bleibt erhalten")
	_equal(Mutator.insert(DnaSequence.new("GGCCTGGCACC", 2), 0, "A").after.reading_start, 3, "Lesebeginn wandert bei Einfügung davor mit")

	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var sequence := DnaSequence.new(DEMO)
	var valid := true
	for i in 300:
		var kind: int = [Mutator.Kind.DELETION, Mutator.Kind.DUPLICATION, Mutator.Kind.INVERSION][i % 3]
		var mutation := Mutator.random_segment_mutation(sequence, kind, rng)
		if not DnaSequence.is_valid(mutation.after.bases) or mutation.kind != kind:
			valid = false
		if mutation.highlight_start + mutation.highlight_length > mutation.after.length():
			valid = false
		sequence = mutation.after if mutation.after.length() > 20 and mutation.after.length() < 200 else DnaSequence.new(DEMO)
	_check(valid, "300 zufällige größere Mutationen bleiben gültig")
	var inside := true
	for i in 200:
		var mutation := Mutator.random_substitution(demo, rng, true)
		if mutation.position < 5 or mutation.position >= 26:
			inside = false
	_check(inside, "Zufallsmutation im Gen trifft nur das Gen und schont das Start-Codon")
	for kind in Mutator.Kind.values():
		_check(not Mutator.kind_name(kind).is_empty(), "Name für Art %d" % kind)
	_equal(Mutator.GENERAL_CAUSES.size(), 6, "sechs Ursachen erklärt")
	_check(Mutator.cause_text(repeat).contains("Wiederholungen"), "Ursache passt zur Art der Mutation")


func _test_protein_texts() -> void:
	print("Texte zum Protein")
	var hbb := DnaSequence.new(HBB)
	var sickle := Mutator.substitute(hbb, 19, "T")
	_equal(
		Mutator.protein_change_text(sickle.before, sickle.after),
		"Aminosäure 7: Glutaminsäure wird zu Valin. Die Gruppe wechselt von „sauer, negativ geladen“ zu „unpolar, wasserscheu“.",
		"Sichelzelle: Text nennt Stelle und Gruppenwechsel"
	)
	var silent := Mutator.substitute(hbb, 20, "A")
	_equal(Mutator.protein_change_text(silent.before, silent.after), "Das Protein bleibt gleich.", "stumm: Protein gleich")
	var nonsense := Mutator.substitute(hbb, 24, "T")
	_equal(
		Mutator.protein_change_text(nonsense.before, nonsense.after),
		"An Stelle 9 steht jetzt ein Stopp-Codon. Das Protein hat jetzt 8 statt 31 Aminosäuren.",
		"Nonsense: Text nennt den Abbruch"
	)
	var demo := DnaSequence.new(DEMO)
	var gone := Mutator.delete(demo, 8, 3)
	_equal(
		Mutator.protein_change_text(gone.before, gone.after),
		"Aminosäure 3 fehlt (Isoleucin). Das Protein hat jetzt 6 statt 7 Aminosäuren.",
		"eine Aminosäure fehlt"
	)
	var doubled := Mutator.duplicate_segment(demo, 5, 6)
	_check(Mutator.protein_change_text(doubled.before, doubled.after).contains("kommen 2 Aminosäuren dazu"), "zwei Aminosäuren dazu")
	var difference := Mutator.protein_difference(sickle.before, sickle.after)
	_equal(difference["prefix"], 6, "Unterschied beginnt an Index 6")
	_equal(difference["before_count"], 1, "eine Aminosäure betroffen")
	_equal(CodonTable.property_of("E"), CodonTable.Property.ACIDIC, "Glutaminsäure ist sauer")
	_equal(CodonTable.property_of("K"), CodonTable.Property.BASIC, "Lysin ist basisch")
	var grouped := 0
	for property: int in CodonTable.PROPERTY_LETTERS:
		grouped += (CodonTable.PROPERTY_LETTERS[property] as String).length()
	_equal(grouped, 20, "jede Aminosäure gehört zu genau einer Gruppe")
	_equal(CodonTable.amino_for("AUG"), "M", "RNA-Codon mit U wird gelesen")
	_equal(DnaSequence.new("ATGTTT").rna(), "AUGUUU", "mRNA trägt U statt T")


## Prüft jeden Eintrag des Katalogs gegen bekannte Fakten zur Krankheit.
func _test_catalog() -> void:
	print("Krankheitskatalog")
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/sequences.json"))
	_equal(entries.size(), 9, "neun Einträge")
	var by_name := {}
	for entry: Dictionary in entries:
		_check(DnaSequence.is_valid(entry["sequenz"]), "%s: gültige Sequenz" % entry["name"])
		var sequence := DnaSequence.new(entry["sequenz"], int(entry.get("lesebeginn", 0)) - 1, int(entry.get("erste_aminosaeure", 1)))
		_check(sequence.translate().start >= 0, "%s: wird übersetzt" % entry["name"])
		if entry.has("krankheit"):
			var mutation := Mutator.from_dictionary(sequence, entry["krankheit"]["mutation"])
			_check(mutation != null, "%s: Mutation passt zur Sequenz" % entry["name"])
			by_name[entry["name"]] = mutation
	_equal(by_name.size(), 8, "acht Krankheiten")

	var sickle: Mutator.Mutation = by_name["Sichelzellanämie"]
	_equal(sickle.after.bases.substr(18, 3), "GTG", "Sichelzellanämie: GAG wird GTG")
	_equal(sickle.effect, Mutator.Effect.MISSENSE, "Sichelzellanämie: Missense")
	_check(Mutator.protein_change_text(sickle.before, sickle.after).begins_with("Aminosäure 7: Glutaminsäure wird zu Valin."), "Sichelzellanämie: Glutaminsäure zu Valin")

	var hb_c: Mutator.Mutation = by_name["Hämoglobin-C-Krankheit"]
	_equal(hb_c.after.bases.substr(18, 3), "AAG", "Hämoglobin C: GAG wird AAG")
	_check(Mutator.protein_change_text(hb_c.before, hb_c.after).begins_with("Aminosäure 7: Glutaminsäure wird zu Lysin."), "Hämoglobin C: Glutaminsäure zu Lysin")

	var thal_39: Mutator.Mutation = by_name["Beta-Thalassämie (Codon 39)"]
	_equal(thal_39.after.bases.substr(117, 3), "TAG", "Thalassämie Codon 39: CAG wird TAG")
	_equal(thal_39.effect, Mutator.Effect.NONSENSE, "Thalassämie Codon 39: Nonsense")
	_equal(thal_39.after.protein().length(), 39, "Thalassämie Codon 39: Abbruch nach 39 Aminosäuren")

	var thal_41: Mutator.Mutation = by_name["Beta-Thalassämie (Codons 41/42)"]
	_equal(thal_41.effect, Mutator.Effect.FRAMESHIFT, "Thalassämie 41/42: Leseraster verschoben")
	_check(thal_41.after.translate().stopped, "Thalassämie 41/42: vorzeitiges Stopp-Codon im Ausschnitt")
	_equal(thal_41.after.protein().substr(0, 41), thal_41.before.protein().substr(0, 41), "Thalassämie 41/42: bis Aminosäure 41 unverändert")
	_equal(thal_41.after.protein().length(), 59, "Thalassämie 41/42: Abbruch nach 59 Aminosäuren (Stopp an Stelle 60)")
	_equal(thal_41.after.protein()[41], "L", "Thalassämie 41/42: an Stelle 42 steht Leucin statt Phenylalanin")

	var brca: Mutator.Mutation = by_name["Erblicher Brust- und Eierstockkrebs (BRCA1)"]
	_equal(brca.effect, Mutator.Effect.FRAMESHIFT, "BRCA1: Leseraster verschoben")
	_equal(brca.after.protein().length(), 38, "BRCA1: Abbruch nach 38 Aminosäuren (Stopp an Stelle 39)")
	_equal(brca.after.protein()[22], "V", "BRCA1: an Stelle 23 steht Valin statt Glutaminsäure")
	_equal(brca.before.protein().substr(0, 24), "MDLSALRVEEVQNVINAMQKILEC", "BRCA1: Anfang des Proteins stimmt")

	var cf: Mutator.Mutation = by_name["Mukoviszidose (ΔF508)"]
	_equal(cf.before.protein(), "PGTIKENIIFGVSYDEYRYRSV", "CFTR: Ausschnitt 499 bis 520")
	_equal(cf.after.protein(), "PGTIKENIIGVSYDEYRYRSV", "ΔF508: nur Phenylalanin fehlt")
	_equal(cf.effect, Mutator.Effect.INFRAME_DELETION, "ΔF508: Leseraster bleibt")
	_equal(
		Mutator.protein_change_text(cf.before, cf.after),
		"Aminosäure 508 fehlt (Phenylalanin). Das Protein hat jetzt 21 statt 22 Aminosäuren.",
		"ΔF508: Text nennt Phenylalanin 508"
	)

	var hd: Mutator.Mutation = by_name["Chorea Huntington"]
	_equal(hd.before.protein(), "MATLEKLMKAFESLKSF" + "Q".repeat(21) + "PPPP", "Huntingtin: Anfang mit 19 CAG und CAA CAG")
	_equal(hd.before.bases.count("CAG"), 20, "Huntington: 19 CAG in Folge plus eines dahinter")
	_equal(hd.after.protein(), "MATLEKLMKAFESLKSF" + "Q".repeat(44) + "PPPP", "Huntington: 23 Glutamin mehr")
	_equal(hd.after.bases.find("CAG".repeat(42)), 51, "Huntington: 42 CAG in Folge")
	_equal(hd.effect, Mutator.Effect.INFRAME_INSERTION, "Huntington: zusätzliche Aminosäuren")

	var ach: Mutator.Mutation = by_name["Achondroplasie"]
	_equal(ach.before.protein(), "VYAGILSYGVGFFLFILVVAAVTLCRLR", "FGFR3: Ausschnitt 372 bis 399")
	_equal(ach.after.bases.substr(24, 3), "AGG", "Achondroplasie: GGG wird AGG")
	_check(Mutator.protein_change_text(ach.before, ach.after).begins_with("Aminosäure 380: Glycin wird zu Arginin."), "Achondroplasie: Glycin 380 zu Arginin")

	var bad := DnaSequence.new("ATGGCC")
	_check(Mutator.from_dictionary(bad, {"art": "tausch", "position": 2, "alt": "G", "neu": "A"}) == null, "falsche erwartete Base wird abgelehnt")
	_check(Mutator.from_dictionary(bad, {"art": "loeschen", "position": 5, "laenge": 9}) == null, "zu lange Deletion wird abgelehnt")
	_check(Mutator.from_dictionary(bad, {"art": "quatsch", "position": 1}) == null, "unbekannte Art wird abgelehnt")


func _test_random() -> void:
	print("Zufallsmutationen")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var sequence := DnaSequence.new(DEMO)
	var consistent := true
	var seen_kinds := {}
	for i in 500:
		var mutation := Mutator.random_mutation(sequence, rng)
		seen_kinds[mutation.kind] = true
		var expected_length := mutation.before.length()
		if mutation.kind == Mutator.Kind.INSERTION:
			expected_length += 1
		elif mutation.kind == Mutator.Kind.DELETION:
			expected_length -= 1
		elif mutation.old_base == mutation.new_base:
			consistent = false
		if mutation.after.length() != expected_length or not DnaSequence.is_valid(mutation.after.bases):
			consistent = false
		sequence = mutation.after
	_check(consistent, "500 Zufallsmutationen in Folge bleiben gültig")
	_equal(seen_kinds.size(), 3, "alle drei Arten kommen vor")
	var tiny := DnaSequence.new("A")
	var tiny_ok := true
	for i in 100:
		if Mutator.random_mutation(tiny, rng).after.length() < 1:
			tiny_ok = false
	_check(tiny_ok, "eine einzelne Base wird nie leer gelöscht")
