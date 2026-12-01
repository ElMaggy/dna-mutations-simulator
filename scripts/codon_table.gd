class_name CodonTable
extends RefCounted
## Der genetische Code: Welches Codon (drei Basen) steht für welche Aminosäure?
##
## Die Tabelle ist nach dem üblichen Schema T, C, A, G sortiert. Das Codon
## "TTT" steht an Stelle 0, "TTC" an Stelle 1 ... "GGG" an Stelle 63.
## RNA-Codons mit U statt T werden genauso gelesen.

const BASES := "TCAG"
const AMINO_LETTERS := "FFLLSSSSYY**CC*WLLLLPPPPHHQQRRRRIIIMTTTTNNKKSSRRVVVVAAAADDEEGGGG"
const STOP := "*"
const START_CODON := "ATG"

## Einbuchstaben-Code -> [Kürzel, voller deutscher Name]
const NAMES := {
	"A": ["Ala", "Alanin"],
	"R": ["Arg", "Arginin"],
	"N": ["Asn", "Asparagin"],
	"D": ["Asp", "Asparaginsäure"],
	"C": ["Cys", "Cystein"],
	"Q": ["Gln", "Glutamin"],
	"E": ["Glu", "Glutaminsäure"],
	"G": ["Gly", "Glycin"],
	"H": ["His", "Histidin"],
	"I": ["Ile", "Isoleucin"],
	"L": ["Leu", "Leucin"],
	"K": ["Lys", "Lysin"],
	"M": ["Met", "Methionin"],
	"F": ["Phe", "Phenylalanin"],
	"P": ["Pro", "Prolin"],
	"S": ["Ser", "Serin"],
	"T": ["Thr", "Threonin"],
	"W": ["Trp", "Tryptophan"],
	"Y": ["Tyr", "Tyrosin"],
	"V": ["Val", "Valin"],
	"*": ["Stopp", "Stopp-Signal"],
}

## Chemische Gruppen der Aminosäuren. Wechselt eine Mutation die Gruppe,
## verändert sich das Protein meist stärker.
enum Property { NONPOLAR, POLAR, ACIDIC, BASIC, STOP }

const PROPERTY_LETTERS := {
	Property.NONPOLAR: "AVLIMFWPG",
	Property.POLAR: "STCYNQ",
	Property.ACIDIC: "DE",
	Property.BASIC: "KRH",
}
const PROPERTY_NAMES := {
	Property.NONPOLAR: "unpolar, wasserscheu",
	Property.POLAR: "polar",
	Property.ACIDIC: "sauer, negativ geladen",
	Property.BASIC: "basisch, positiv geladen",
	Property.STOP: "Stopp",
}
const PROPERTY_COLORS := {
	Property.NONPOLAR: Color(0.85, 0.72, 0.45),
	Property.POLAR: Color(0.45, 0.80, 0.62),
	Property.ACIDIC: Color(0.92, 0.38, 0.40),
	Property.BASIC: Color(0.42, 0.58, 0.95),
	Property.STOP: Color(0.55, 0.55, 0.60),
}


## Gibt den Einbuchstaben-Code der Aminosäure zurück, "*" für Stopp
## und "" für ein ungültiges Codon.
static func amino_for(codon: String) -> String:
	if codon.length() != 3:
		return ""
	var dna := codon.to_upper().replace("U", "T")
	var first: int = BASES.find(dna[0])
	var second: int = BASES.find(dna[1])
	var third: int = BASES.find(dna[2])
	if first < 0 or second < 0 or third < 0:
		return ""
	return AMINO_LETTERS[first * 16 + second * 4 + third]


static func is_stop(codon: String) -> bool:
	return amino_for(codon) == STOP


## Kürzel mit drei Buchstaben, zum Beispiel "Glu".
static func short_name(letter: String) -> String:
	if not NAMES.has(letter):
		return "?"
	var entry: Array = NAMES[letter]
	return entry[0]


## Voller Name, zum Beispiel "Glutaminsäure".
static func full_name(letter: String) -> String:
	if not NAMES.has(letter):
		return "Unbekannt"
	var entry: Array = NAMES[letter]
	return entry[1]


## Chemische Gruppe einer Aminosäure.
static func property_of(letter: String) -> int:
	for property: int in PROPERTY_LETTERS:
		var letters: String = PROPERTY_LETTERS[property]
		if letters.contains(letter) and not letter.is_empty():
			return property
	return Property.STOP


static func property_name(letter: String) -> String:
	return PROPERTY_NAMES[property_of(letter)]


static func property_color(letter: String) -> Color:
	return PROPERTY_COLORS[property_of(letter)]


## Alle 64 Codons in Tabellen-Reihenfolge.
static func all_codons() -> PackedStringArray:
	var result := PackedStringArray()
	for first in BASES:
		for second in BASES:
			for third in BASES:
				result.append(first + second + third)
	return result
