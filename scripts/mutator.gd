class_name Mutator
extends RefCounted
## Erzeugt Mutationen und bestimmt, was sie für das Protein bedeuten.

## Was an der DNA passiert.
enum Kind {
	SUBSTITUTION,     ## eine Base wird getauscht
	INSERTION,        ## Basen kommen dazu
	DELETION,         ## Basen fallen weg
	DUPLICATION,      ## ein Abschnitt wird verdoppelt
	INVERSION,        ## ein Abschnitt wird umgedreht
	REPEAT_EXPANSION, ## eine Wiederholung wird länger
}

## Was das für das Protein bedeutet.
enum Effect {
	NONE,              ## Mutation liegt außerhalb des Gens
	SILENT,            ## Codon geändert, Aminosäure gleich
	MISSENSE,          ## eine Aminosäure geändert
	NONSENSE,          ## neues Stopp-Codon, Protein bricht ab
	FRAMESHIFT,        ## Leseraster verschoben
	START_CHANGED,     ## Start-Codon zerstört oder verschoben
	STOP_LOST,         ## Stopp-Codon zerstört, Protein wird länger
	INFRAME_DELETION,  ## ganze Aminosäuren fehlen
	INFRAME_INSERTION, ## ganze Aminosäuren kommen dazu
	MULTIPLE,          ## mehrere Aminosäuren geändert, Länge gleich
}

## Kurze Texte zu den Ursachen von Mutationen: [Überschrift, Erklärung].
const GENERAL_CAUSES := [
	["Kopierfehler", "Vor jeder Zellteilung wird die DNA kopiert. Dabei baut die Polymerase selten eine falsche Base ein. Korrekturlesen und Reparatur fangen fast alle Fehler ab, einzelne bleiben."],
	["Zerfall von Basen", "Basen verändern sich von selbst. Cytosin verliert zum Beispiel eine Aminogruppe und wird dann wie Thymin gelesen."],
	["UV-Licht", "Sonnenlicht verklebt benachbarte Basen im selben Strang. Wird das falsch repariert, entsteht ein Basentausch."],
	["Chemikalien", "Manche Stoffe, etwa im Tabakrauch, hängen sich an Basen oder schieben sich dazwischen. Das führt zu Tausch, Einfügung oder Verlust."],
	["Strahlung", "Röntgen- und radioaktive Strahlung können beide Stränge brechen. Falsch geflickte Brüche löschen, verdoppeln oder drehen ganze Abschnitte."],
	["Wiederholungen", "In Abschnitten mit vielen gleichen Einheiten verrutscht die Polymerase leicht. Die Wiederholung wird dann länger oder kürzer."],
]


## Eine einzelne Mutation mit Vorher- und Nachher-Zustand.
class Mutation extends RefCounted:
	var kind: int = Kind.SUBSTITUTION
	## Position in der Sequenz vor der Mutation (0 = erste Base).
	var position: int = 0
	## Die entfernten Basen ("" bei einer Einfügung).
	var old_text: String = ""
	## Die neuen Basen ("" bei einer Deletion).
	var new_text: String = ""
	## Länge des betroffenen Abschnitts in Basen.
	var length: int = 1
	## Die Einheit einer Wiederholung, zum Beispiel "CAG".
	var repeat_unit: String = ""
	## Wo die Änderung in der neuen Sequenz liegt. Bei einer Deletion ist
	## die Länge 0, dann markiert der Start die Nahtstelle.
	var highlight_start: int = 0
	var highlight_length: int = 0
	var before: DnaSequence
	var after: DnaSequence
	var effect: int = Effect.NONE

	## Kurzformen für Mutationen einer einzelnen Base.
	var old_base: String:
		get:
			return old_text
	var new_base: String:
		get:
			return new_text

	## Ein Satz, der die Änderung an der DNA beschreibt.
	func describe() -> String:
		var first := position + 1
		var last := position + length
		match kind:
			Kind.SUBSTITUTION:
				return "Position %d: %s wird zu %s" % [first, old_text, new_text]
			Kind.INSERTION:
				if new_text.length() == 1:
					return "Position %d: %s wird eingefügt" % [first, new_text]
				return "Vor Position %d werden %d Basen eingefügt (%s)" % [first, new_text.length(), _shorten(new_text)]
			Kind.DELETION:
				if old_text.length() == 1:
					return "Position %d: %s fällt weg" % [first, old_text]
				return "Position %d bis %d: %d Basen fallen weg (%s)" % [first, last, old_text.length(), _shorten(old_text)]
			Kind.DUPLICATION:
				return "Position %d bis %d wird verdoppelt (%d Basen)" % [first, last, length]
			Kind.INVERSION:
				return "Position %d bis %d wird umgedreht (%d Basen)" % [first, last, length]
			_:
				var copies := new_text.length() / maxi(repeat_unit.length(), 1)
				return "Die Wiederholung %s wird um %d Einheiten länger" % [repeat_unit, copies]

	func _shorten(text: String) -> String:
		return text if text.length() <= 12 else text.substr(0, 12) + "…"


# ---------------------------------------------------------------------------
# Mutationen erzeugen
# ---------------------------------------------------------------------------

## Tauscht die Base an einer Stelle aus.
static func substitute(sequence: DnaSequence, position: int, new_base: String) -> Mutation:
	return _replace(sequence, position, 1, new_base, Kind.SUBSTITUTION)


## Fügt eine oder mehrere Basen vor der angegebenen Stelle ein.
static func insert(sequence: DnaSequence, position: int, new_bases: String) -> Mutation:
	return _replace(sequence, position, 0, new_bases, Kind.INSERTION)


## Entfernt eine oder mehrere Basen ab der angegebenen Stelle.
static func delete(sequence: DnaSequence, position: int, count: int = 1) -> Mutation:
	return _replace(sequence, position, count, "", Kind.DELETION)


## Verdoppelt einen Abschnitt: Die Kopie landet direkt hinter dem Original.
static func duplicate_segment(sequence: DnaSequence, position: int, count: int) -> Mutation:
	var segment := sequence.bases.substr(position, count)
	var mutation := _replace(sequence, position + count, 0, segment, Kind.DUPLICATION)
	mutation.position = position
	mutation.length = count
	mutation.effect = classify(mutation)
	return mutation


## Dreht einen Abschnitt um. Weil die beiden Stränge gegenläufig sind,
## steht danach der Gegenstrang in umgekehrter Reihenfolge an der Stelle.
static func invert_segment(sequence: DnaSequence, position: int, count: int) -> Mutation:
	var segment := sequence.bases.substr(position, count)
	return _replace(sequence, position, count, DnaSequence.reverse_complement(segment), Kind.INVERSION)


## Verlängert eine Wiederholung um zusätzliche Einheiten, zum Beispiel
## um 23 weitere CAG.
static func expand_repeat(sequence: DnaSequence, position: int, unit: String, copies: int) -> Mutation:
	var mutation := _replace(sequence, position, 0, unit.repeat(copies), Kind.REPEAT_EXPANSION)
	mutation.repeat_unit = unit
	return mutation


## Gemeinsamer Kern: schneidet cut_length Basen heraus und setzt inserted ein.
static func _replace(sequence: DnaSequence, cut_start: int, cut_length: int, inserted: String, kind: int) -> Mutation:
	var mutation := Mutation.new()
	mutation.kind = kind
	mutation.position = cut_start
	mutation.old_text = sequence.bases.substr(cut_start, cut_length)
	mutation.new_text = inserted
	mutation.length = maxi(cut_length, inserted.length())
	mutation.highlight_start = cut_start
	mutation.highlight_length = inserted.length()
	mutation.before = sequence.copy()
	mutation.after = sequence.copy()
	mutation.after.bases = (
		sequence.bases.substr(0, cut_start) + inserted + sequence.bases.substr(cut_start + cut_length)
	)
	# Ein fest vorgegebener Lesebeginn wandert mit, wenn sich davor etwas ändert.
	if sequence.reading_start >= 0 and cut_start < sequence.reading_start:
		mutation.after.reading_start = maxi(0, sequence.reading_start + inserted.length() - cut_length)
	mutation.effect = classify(mutation)
	return mutation


## Baut eine Mutation aus einem Eintrag des Katalogs (data/sequences.json).
## Positionen zählen dort ab 1. Gibt null zurück, wenn der Eintrag nicht
## zur Sequenz passt.
static func from_dictionary(sequence: DnaSequence, data: Dictionary) -> Mutation:
	var position := int(data.get("position", 0)) - 1
	if position < 0 or position > sequence.length():
		push_warning("Mutation im Katalog: Position liegt außerhalb der Sequenz")
		return null
	var expected := str(data.get("alt", ""))
	match str(data.get("art", "")):
		"tausch":
			var new_base := str(data.get("neu", ""))
			if position >= sequence.length() or new_base.length() != 1 or not DnaSequence.is_valid(new_base):
				push_warning("Mutation im Katalog: ungültiger Tausch")
				return null
			if not expected.is_empty() and sequence.base_at(position) != expected:
				push_warning("Mutation im Katalog: an der Stelle steht nicht %s" % expected)
				return null
			return substitute(sequence, position, new_base)
		"loeschen":
			var count := int(data.get("laenge", 1))
			if count < 1 or position + count > sequence.length():
				push_warning("Mutation im Katalog: ungültige Deletion")
				return null
			if not expected.is_empty() and sequence.bases.substr(position, count) != expected:
				push_warning("Mutation im Katalog: an der Stelle steht nicht %s" % expected)
				return null
			return delete(sequence, position, count)
		"einfuegen":
			var new_bases := str(data.get("basen", ""))
			if not DnaSequence.is_valid(new_bases):
				push_warning("Mutation im Katalog: ungültige Einfügung")
				return null
			return insert(sequence, position, new_bases)
		"wiederholung":
			var unit := str(data.get("einheit", ""))
			var copies := int(data.get("kopien", 0))
			if not DnaSequence.is_valid(unit) or copies < 1:
				push_warning("Mutation im Katalog: ungültige Wiederholung")
				return null
			return expand_repeat(sequence, position, unit, copies)
	push_warning("Mutation im Katalog: unbekannte Art")
	return null


# ---------------------------------------------------------------------------
# Zufällige Mutationen
# ---------------------------------------------------------------------------

## Zufälliger Basentausch an einer zufälligen Stelle.
static func random_substitution(sequence: DnaSequence, rng: RandomNumberGenerator = null, inside_gene: bool = false) -> Mutation:
	rng = _ensure_rng(rng)
	var position := _random_position(sequence, rng, 1, inside_gene)
	var other_bases := DnaSequence.VALID_BASES.replace(sequence.base_at(position), "")
	var new_base: String = other_bases[rng.randi_range(0, other_bases.length() - 1)]
	return substitute(sequence, position, new_base)


## Fügt an zufälliger Stelle eine zufällige Base ein.
static func random_insertion(sequence: DnaSequence, rng: RandomNumberGenerator = null, inside_gene: bool = false) -> Mutation:
	rng = _ensure_rng(rng)
	var base: String = DnaSequence.VALID_BASES[rng.randi_range(0, 3)]
	return insert(sequence, _random_position(sequence, rng, 1, inside_gene), base)


## Löscht eine zufällige Base.
static func random_deletion(sequence: DnaSequence, rng: RandomNumberGenerator = null, inside_gene: bool = false) -> Mutation:
	rng = _ensure_rng(rng)
	return delete(sequence, _random_position(sequence, rng, 1, inside_gene))


## Zufällige größere Mutation: kind ist DELETION, DUPLICATION oder INVERSION.
## Der Abschnitt ist 3 bis 12 Basen lang und liegt möglichst im Gen.
static func random_segment_mutation(sequence: DnaSequence, kind: int, rng: RandomNumberGenerator = null) -> Mutation:
	rng = _ensure_rng(rng)
	var count := mini(rng.randi_range(3, 12), maxi(sequence.length() - 1, 1))
	var position := _random_position(sequence, rng, count, true)
	match kind:
		Kind.DUPLICATION:
			return duplicate_segment(sequence, position, count)
		Kind.INVERSION:
			return invert_segment(sequence, position, count)
		_:
			return delete(sequence, position, count)


## Zufällige Mutation einer einzelnen Base: Tausch, Einfügung oder Verlust.
static func random_mutation(sequence: DnaSequence, rng: RandomNumberGenerator = null) -> Mutation:
	rng = _ensure_rng(rng)
	var kind := rng.randi_range(0, 2)
	# Eine Sequenz mit nur einer Base darf nicht leer gelöscht werden.
	if kind == Kind.DELETION and sequence.length() <= 1:
		kind = Kind.SUBSTITUTION
	match kind:
		Kind.INSERTION:
			var base: String = DnaSequence.VALID_BASES[rng.randi_range(0, 3)]
			return insert(sequence, rng.randi_range(0, sequence.length()), base)
		Kind.DELETION:
			return delete(sequence, rng.randi_range(0, sequence.length() - 1))
		_:
			return random_substitution(sequence, rng)


static func _ensure_rng(rng: RandomNumberGenerator) -> RandomNumberGenerator:
	if rng != null:
		return rng
	var fresh := RandomNumberGenerator.new()
	fresh.randomize()
	return fresh


## Zufälliger Start für einen Abschnitt von count Basen. Mit inside_gene
## liegt er im übersetzten Teil, falls dieser groß genug ist.
static func _random_position(sequence: DnaSequence, rng: RandomNumberGenerator, count: int, inside_gene: bool) -> int:
	var first := 0
	var last := sequence.length() - count
	if inside_gene:
		var translation := sequence.translate()
		# Das Start-Codon bleibt verschont, damit der Effekt im Protein sichtbar wird.
		var gene_first := translation.start + (3 if sequence.reading_start < 0 else 0)
		var gene_last := translation.end - count
		if translation.start >= 0 and gene_last >= gene_first:
			first = gene_first
			last = gene_last
	return rng.randi_range(first, maxi(first, last))


# ---------------------------------------------------------------------------
# Folgen für das Protein
# ---------------------------------------------------------------------------

## Vergleicht das Protein vor und nach der Mutation.
static func classify(mutation: Mutation) -> int:
	var before: DnaSequence.TranslationResult = mutation.before.translate()
	var after: DnaSequence.TranslationResult = mutation.after.translate()

	# Ohne Start-Codon gibt es kein Gen, das sich ändern könnte.
	if before.start < 0 and after.start < 0:
		return Effect.NONE

	var single_swap: bool = mutation.kind == Kind.SUBSTITUTION and mutation.old_text.length() == 1
	if before.amino_with_stop() == after.amino_with_stop():
		var inside_gene: bool = (
			before.start >= 0
			and mutation.position >= before.start
			and mutation.position < before.end
		)
		if single_swap and inside_gene:
			return Effect.SILENT
		return Effect.NONE

	if single_swap:
		if before.start != after.start:
			return Effect.START_CHANGED
		if after.stopped and after.amino.length() < before.amino.length():
			return Effect.NONSENSE
		if before.stopped and after.amino.length() > before.amino.length():
			return Effect.STOP_LOST
		return Effect.MISSENSE

	# Liegt die Änderung vor dem Start-Codon, ist ein neuer Start entstanden.
	if before.start >= 0 and mutation.position < before.start and mutation.before.reading_start < 0:
		return Effect.START_CHANGED
	if after.start < 0:
		return Effect.START_CHANGED

	var length_change := mutation.new_text.length() - mutation.old_text.length()
	if length_change % 3 != 0:
		return Effect.FRAMESHIFT
	# Durch drei teilbar: Das Leseraster bleibt erhalten. Ist das Protein
	# trotzdem kürzer, als die Basenzahl erklärt, ist ein Stopp-Codon entstanden.
	var amino_change := after.amino.length() - before.amino.length()
	if after.stopped and amino_change < length_change / 3:
		return Effect.NONSENSE
	if length_change < 0:
		return Effect.INFRAME_DELETION
	if length_change > 0:
		return Effect.INFRAME_INSERTION
	var difference := protein_difference(mutation.before, mutation.after)
	if difference["before_count"] == 1 and difference["after_count"] == 1:
		return Effect.MISSENSE
	return Effect.MULTIPLE


## Findet den veränderten Teil zweier Proteine. Gleiche Anfänge und gleiche
## Enden werden abgezogen, übrig bleibt der Bereich dazwischen.
## Liefert: prefix und suffix (Zahl gleicher Aminosäuren am Anfang und am
## Ende), before_count und after_count (Länge des veränderten Bereichs davor
## und danach). Ein Stopp-Signal zählt dabei wie eine Aminosäure.
static func protein_difference(before: DnaSequence, after: DnaSequence) -> Dictionary:
	var a := before.translate().amino_with_stop()
	var b := after.translate().amino_with_stop()
	var prefix := 0
	while prefix < a.length() and prefix < b.length() and a[prefix] == b[prefix]:
		prefix += 1
	var suffix := 0
	while (
		suffix < a.length() - prefix
		and suffix < b.length() - prefix
		and a[a.length() - 1 - suffix] == b[b.length() - 1 - suffix]
	):
		suffix += 1
	return {
		"prefix": prefix,
		"suffix": suffix,
		"before_count": a.length() - prefix - suffix,
		"after_count": b.length() - prefix - suffix,
	}


## Ein bis zwei Sätze dazu, was sich am Protein geändert hat.
static func protein_change_text(before: DnaSequence, after: DnaSequence) -> String:
	var old := before.translate()
	var new := after.translate()
	if old.start < 0 and new.start < 0:
		return "Die Sequenz enthält kein Gen, es entsteht kein Protein."
	if new.start < 0:
		return "Ohne Start-Codon entsteht kein Protein mehr."
	if old.amino_with_stop() == new.amino_with_stop():
		return "Das Protein bleibt gleich."
	var difference := protein_difference(before, after)
	var prefix: int = difference["prefix"]
	var before_count: int = difference["before_count"]
	var after_count: int = difference["after_count"]
	var number := after.first_codon_number + prefix
	var length_note := ""
	if old.amino.length() != new.amino.length():
		length_note = " Das Protein hat jetzt %d statt %d Aminosäuren." % [new.amino.length(), old.amino.length()]

	# Vorzeitiger Abbruch: Die erste veränderte Stelle ist das Stopp-Signal.
	if new.stopped and prefix == new.amino.length() and new.amino.length() < old.amino.length():
		return "An Stelle %d steht jetzt ein Stopp-Codon.%s" % [number, length_note]
	# Das Stopp-Signal am Ende zählt nicht als veränderte Aminosäure.
	if difference["suffix"] == 0:
		if new.stopped and after_count > 0:
			after_count -= 1
		if old.stopped and before_count > 0:
			before_count -= 1
	if before_count == 1 and after_count == 1:
		var old_letter: String = old.amino_with_stop()[prefix]
		var new_letter: String = new.amino_with_stop()[prefix]
		if old_letter == CodonTable.STOP:
			return "Das Stopp-Codon ist weg, das Protein wird länger.%s" % length_note
		var text := "Aminosäure %d: %s wird zu %s." % [
			number, CodonTable.full_name(old_letter), CodonTable.full_name(new_letter)
		]
		if CodonTable.property_of(old_letter) != CodonTable.property_of(new_letter):
			text += " Die Gruppe wechselt von „%s“ zu „%s“." % [
				CodonTable.property_name(old_letter), CodonTable.property_name(new_letter)
			]
		return text
	if after_count == 0:
		if before_count == 1:
			return "Aminosäure %d fehlt (%s).%s" % [number, CodonTable.full_name(old.amino_with_stop()[prefix]), length_note]
		return "Ab Stelle %d fehlen %d Aminosäuren.%s" % [number, before_count, length_note]
	if before_count == 0:
		return "Ab Stelle %d kommen %d Aminosäuren dazu.%s" % [number, after_count, length_note]
	if new.stopped and difference["suffix"] == 0 and new.amino.length() < old.amino.length():
		return "Ab Stelle %d sind %d Aminosäuren anders, dann folgt ein vorzeitiges Stopp-Codon.%s" % [number, after_count, length_note]
	return "Ab Stelle %d sind %d Aminosäuren anders.%s" % [number, after_count, length_note]


# ---------------------------------------------------------------------------
# Namen und Erklärungen
# ---------------------------------------------------------------------------

## Deutscher Name des Mutationstyps.
static func effect_name(effect: int) -> String:
	match effect:
		Effect.SILENT:
			return "Stumme Mutation"
		Effect.MISSENSE:
			return "Missense-Mutation"
		Effect.NONSENSE:
			return "Nonsense-Mutation"
		Effect.FRAMESHIFT:
			return "Leseraster-Verschiebung"
		Effect.START_CHANGED:
			return "Start-Codon verändert"
		Effect.STOP_LOST:
			return "Stopp-Codon verloren"
		Effect.INFRAME_DELETION:
			return "Aminosäuren fehlen"
		Effect.INFRAME_INSERTION:
			return "Zusätzliche Aminosäuren"
		Effect.MULTIPLE:
			return "Mehrere Aminosäuren verändert"
		_:
			return "Ohne Wirkung"


## Ein Satz, der die Folge für das Protein erklärt.
static func effect_explanation(effect: int) -> String:
	match effect:
		Effect.SILENT:
			return "Das Codon ist anders, steht aber für dieselbe Aminosäure. Das Protein bleibt gleich."
		Effect.MISSENSE:
			return "Eine Aminosäure im Protein wird durch eine andere ersetzt."
		Effect.NONSENSE:
			return "Ein Stopp-Codon ist entstanden. Das Protein bricht vorzeitig ab."
		Effect.FRAMESHIFT:
			return "Das Leseraster ist verschoben. Alle Aminosäuren hinter der Stelle ändern sich."
		Effect.START_CHANGED:
			return "Das Start-Codon hat sich geändert. Die Übersetzung beginnt an anderer Stelle oder gar nicht."
		Effect.STOP_LOST:
			return "Das Stopp-Codon ist zerstört. Das Protein wird länger als vorgesehen."
		Effect.INFRAME_DELETION:
			return "Die Zahl der fehlenden Basen ist durch drei teilbar. Das Leseraster bleibt, aber dem Protein fehlen Aminosäuren."
		Effect.INFRAME_INSERTION:
			return "Die Zahl der neuen Basen ist durch drei teilbar. Das Leseraster bleibt, aber das Protein bekommt zusätzliche Aminosäuren."
		Effect.MULTIPLE:
			return "Das Leseraster bleibt, aber im betroffenen Abschnitt stehen andere Aminosäuren."
		_:
			return "Die Änderung liegt außerhalb des Gens. Das Protein bleibt gleich."


## Deutscher Name für das, was an der DNA passiert.
static func kind_name(kind: int) -> String:
	match kind:
		Kind.SUBSTITUTION:
			return "Basentausch"
		Kind.INSERTION:
			return "Einfügung"
		Kind.DELETION:
			return "Deletion"
		Kind.DUPLICATION:
			return "Verdopplung"
		Kind.INVERSION:
			return "Umkehrung"
		_:
			return "Verlängerte Wiederholung"


## Ein Satz zur typischen Ursache einer solchen Mutation.
static func cause_text(mutation: Mutation) -> String:
	match mutation.kind:
		Kind.SUBSTITUTION:
			return "Typische Ursache: ein Kopierfehler bei der Replikation oder eine chemisch veränderte Base, etwa durch UV-Licht oder Tabakrauch."
		Kind.REPEAT_EXPANSION:
			return "Typische Ursache: In langen Wiederholungen verrutscht die Polymerase beim Kopieren und baut Einheiten doppelt ein."
		Kind.DUPLICATION, Kind.INVERSION:
			return "Typische Ursache: ein falsch reparierter Bruch beider Stränge oder ein fehlerhafter Austausch zwischen ähnlichen Abschnitten."
		_:
			if mutation.length <= 2:
				return "Typische Ursache: Die Polymerase verrutscht beim Kopieren, oft in Abschnitten mit gleichen Basen hintereinander."
			return "Typische Ursache: ein falsch reparierter Bruch beider Stränge, zum Beispiel nach Strahlung, oder ein Verrutschen beim Kopieren."
