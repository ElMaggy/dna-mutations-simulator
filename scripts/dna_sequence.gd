class_name DnaSequence
extends RefCounted
## Eine DNA-Sequenz aus den Basen A, T, C und G.
##
## Diese Klasse kennt nur die Biologie und nichts von 3D. Sie lässt sich
## deshalb ohne Grafik testen (siehe tests/test_logic.gd).

const VALID_BASES := "ATCG"
const COMPLEMENT := {"A": "T", "T": "A", "C": "G", "G": "C"}


## Ergebnis einer Übersetzung von DNA in eine Aminosäure-Kette.
class TranslationResult extends RefCounted:
	## Position des ersten gelesenen Codons, -1 wenn es keines gibt.
	var start: int = -1
	## Position direkt hinter dem letzten gelesenen Codon.
	var end: int = -1
	## Alle gelesenen Codons, das Stopp-Codon eingeschlossen.
	var codons := PackedStringArray()
	## Aminosäure-Kette als Einbuchstaben-Codes, ohne das Stopp-Signal.
	var amino: String = ""
	## true, wenn ein Stopp-Codon die Übersetzung beendet hat.
	var stopped: bool = false

	## Die Kette mit "*" am Ende, falls ein Stopp-Codon gelesen wurde.
	## Praktisch zum Vergleichen zweier Proteine.
	func amino_with_stop() -> String:
		return amino + ("*" if stopped else "")


## Die Basenfolge des ersten Strangs, immer in Großbuchstaben.
var bases: String = ""
## Feste Stelle, an der das Ablesen beginnt. -1 heißt: am ersten ATG.
## Ausschnitte mitten aus einem Gen haben kein eigenes Start-Codon und
## geben deshalb ihr Leseraster vor.
var reading_start: int = -1
## Nummer der ersten gelesenen Aminosäure im vollständigen Protein. Bei
## einem Ausschnitt ab Codon 499 steht hier 499.
var first_codon_number: int = 1


func _init(text: String = "", fixed_reading_start: int = -1, codon_number: int = 1) -> void:
	bases = clean(text)
	reading_start = fixed_reading_start
	first_codon_number = codon_number


## Entfernt Leerzeichen und Zeilenumbrüche und macht alles groß.
static func clean(text: String) -> String:
	var result := ""
	for character in text.to_upper():
		if character in [" ", "\n", "\r", "\t"]:
			continue
		result += character
	return result


## true, wenn der Text nur aus A, T, C und G besteht und nicht leer ist.
static func is_valid(text: String) -> bool:
	var cleaned := clean(text)
	if cleaned.is_empty():
		return false
	for character in cleaned:
		if VALID_BASES.find(character) < 0:
			return false
	return true


## Die Partnerbase: A paart mit T, C paart mit G.
static func complement_of(base: String) -> String:
	return COMPLEMENT.get(base, "?")


## Der Gegenstrang in umgekehrter Richtung gelesen. So sieht ein Abschnitt
## aus, der herausgeschnitten und verkehrt herum wieder eingesetzt wurde.
static func reverse_complement(text: String) -> String:
	var result := ""
	for index in range(text.length() - 1, -1, -1):
		result += complement_of(text[index])
	return result


func length() -> int:
	return bases.length()


func base_at(index: int) -> String:
	return bases[index]


## Der Gegenstrang, Base für Base gepaart.
func complement_strand() -> String:
	var result := ""
	for base in bases:
		result += complement_of(base)
	return result


## Die mRNA zu dieser Sequenz: dieselbe Folge, aber mit U statt T.
func rna() -> String:
	return bases.replace("T", "U")


func copy() -> DnaSequence:
	return DnaSequence.new(bases, reading_start, first_codon_number)


## Liest ab dem Start in Dreierschritten, bis ein Stopp-Codon kommt oder
## die Sequenz endet. Der Start ist das erste ATG oder reading_start.
func translate() -> TranslationResult:
	var result := TranslationResult.new()
	if reading_start >= 0:
		result.start = reading_start if reading_start + 3 <= bases.length() else -1
	else:
		result.start = bases.find(CodonTable.START_CODON)
	if result.start < 0:
		return result
	var index := result.start
	while index + 3 <= bases.length():
		var codon := bases.substr(index, 3)
		result.codons.append(codon)
		index += 3
		if CodonTable.is_stop(codon):
			result.stopped = true
			break
		result.amino += CodonTable.amino_for(codon)
	result.end = index
	return result


## Kurzform: nur die Aminosäure-Kette.
func protein() -> String:
	return translate().amino
