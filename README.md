# DNA-Mutations-Simulator

Zeigt eine DNA-Sequenz als drehbare 3D-Doppelhelix, löst Mutationen aus und zeigt ihre Folgen für das Protein. Gebaut mit Godot 4.7.2 und GDScript, ohne Plugins oder fremde 3D-Modelle.

## Starten

1. Godot 4.7.2 öffnen und im Projektmanager auf „Importieren“ klicken.
2. Diesen Ordner wählen und die Datei `project.godot` öffnen.
3. Im Editor F5 drücken.

## Die drei Ansichten

Oben im Bedienfeld wechselst du zwischen den Ansichten. Die gewählte Sequenz und alle Mutationen bleiben dabei erhalten.

### Mutation

- **Krankheits-Mutation auslösen:** wendet die echte Mutation der gewählten Krankheit auf die gesunde Sequenz an.
- **Einzelne Base:** Tausch, Einfügen, Löschen an zufälliger Stelle im Gen.
- **Ganzer Abschnitt:** Verdoppeln, Umdrehen, Löschen von 3 bis 12 Basen.
- **Rückgängig** und **Zurücksetzen** führen zurück zur Ausgangssequenz.
- **Woher kommen Mutationen?** klappt einen kurzen Text zu den Ursachen auf.

Die veränderte Stelle leuchtet an der Helix, die Kamera fährt hin. Die Leiste unten zeigt Typ, Folge für das Protein und eine typische Ursache. Darunter stehen die Codons vorher und nachher, veränderte Aminosäuren sind farbig hinterlegt.

### Gen zu Protein

Die RNA-Polymerase schreibt die DNA in mRNA ab (U statt T). Danach liest das Ribosom die mRNA in Dreierschritten und baut die Kette der Aminosäuren. Die Kugeln sind nach chemischer Gruppe gefärbt: sandfarben unpolar, grün polar, rot sauer, blau basisch.

### Replikation

Die Helikase trennt die Stränge, an jedem alten Strang (grau) entsteht ein neuer (türkis). Am Ende liegen zwei Kopien vor.

- **Fehlerrate 0 %:** fehlerfreie Kopie.
- **Fehlerrate über 0 %:** Die Polymerase baut ab und zu eine falsche Base ein (rot markiert).
- **Korrekturlesen:** entfernt neun von zehn Fehlern kurz nach dem Einbau.
- **Gebliebene Fehler als Mutation ansehen:** zeigt in der Ansicht „Mutation“, was die Fehler für das Protein bedeuten.

## Bedienung

| Eingabe | Wirkung |
| --- | --- |
| Linke Maustaste ziehen | Ansicht frei drehen, ohne Anschlag |
| Mausrad | Zoomen |
| Rechte Maustaste ziehen | Ansicht verschieben, immer in Mausrichtung |
| R | Ansicht zurücksetzen |
| F11 oder Alt+Eingabe | Vollbild ein und aus |
| Esc | Vollbild verlassen |

Unter „Anzeige und Steuerung“ im Bedienfeld stehen Eigendrehung, Buchstaben, die Größe der Oberfläche und Vollbild. Der Knopf oben rechts im Feld klappt es ein.

Vollbild funktioniert nicht, solange das Programm eingebettet im Godot-Editor läuft (Reiter „Spiel“). Schalte dort die Einbettung ab und starte neu, dann öffnet sich ein eigenes Fenster.

## Fenstergröße und Auflösung

Das Fenster lässt sich frei ziehen, die Ansicht passt sich an:

- Die Oberfläche wächst mit der Fensterhöhe. In 1440p ist sie größer als in 1080p und bleibt dadurch gleich gut lesbar.
- Mehr Breite vergrößert nichts. Auf einem Ultrawide-Monitor bekommt die 3D-Ansicht den zusätzlichen Platz.
- In hohen oder schmalen Fenstern rückt die Helix unter das Bedienfeld. Unter 700 Einheiten Breite klappt das Feld von selbst ein.
- Der Regler „Größe der Oberfläche“ stellt Schrift und Felder zwischen 60 % und 200 % ein. Der Wert wird gespeichert.
- Passt der Inhalt eines Feldes nicht mehr ins Fenster, lässt er sich scrollen.

## Web-Version

Online: https://elmaggy.github.io/dna-mutations-simulator/

Das Projekt läuft auch im Browser. Gerendert wird auf dem Gerät des Besuchers mit WebGL 2, ein Server liefert nur die Dateien aus.

Bauen in PowerShell im Projektordner, mit dem Pfad zur eigenen Godot-Datei. Vorher im Editor unter „Editor → Exportvorlagen verwalten“ die Vorlagen für 4.7.2 installieren.

```powershell
mkdir build\web
& "C:\Pfad\zu\Godot_v4.7.2-stable_win64.exe" --headless --path . --export-release "Web" build/web/index.html
```

Der Ordner `build/web` enthält danach die fertige Website, rund 39 MB, davon fast alles die Godot-Engine als `index.wasm`. Er lässt sich auf jeden Webspace für statische Dateien legen. Ein Doppelklick auf `index.html` reicht nicht, der Browser braucht einen Webserver, zum Testen etwa `python -m http.server` im Ordner `build/web`.

GitHub baut die Website bei jeder Änderung auf `main` selbst neu und stellt sie auf GitHub Pages bereit. Der Ablauf steht in `.github/workflows/web.yml`, vorher laufen dort die Tests.

Besonderheiten im Browser:

- Auf Touch-Geräten dreht ein Finger die Ansicht, zwei Finger zoomen und verschieben.
- Auf Handys klappt das Bedienfeld von selbst ein, der Knopf „+“ öffnet es.
- Die Schrift der Codon-Leiste ist im Browser nicht gleich breit, weil dort keine Systemschriften zur Verfügung stehen.
- F11 gehört im Browser dem Browser selbst. Der Vollbild-Knopf unter „Anzeige und Steuerung“ funktioniert.

## Der Katalog

Die Sequenzen stehen in `data/sequences.json`. Die Ausschnitte der echten Gene stammen aus der Ensembl-Datenbank (rest.ensembl.org, kodierende Sequenz des genannten Transkripts).

| Eintrag | Gen und Transkript | Mutation |
| --- | --- | --- |
| Sichelzellanämie | HBB, ENST00000335295 | Position 20: A wird zu T (GAG wird GTG) |
| Hämoglobin-C-Krankheit | HBB, ENST00000335295 | Position 19: G wird zu A (GAG wird AAG) |
| Beta-Thalassämie (Codon 39) | HBB, ENST00000335295 | Position 118: C wird zu T (CAG wird TAG) |
| Beta-Thalassämie (Codons 41/42) | HBB, ENST00000335295 | Position 126 bis 129: CTTT fällt weg |
| Erblicher Brust- und Eierstockkrebs | BRCA1, ENST00000357654 | Position 68 und 69: AG fällt weg (185delAG) |
| Mukoviszidose (ΔF508) | CFTR, ENST00000003084, ab Codon 499 | drei Basen CTT fallen weg (c.1521 bis 1523) |
| Chorea Huntington | HTT, ENST00000355072 | CAG-Wiederholung wächst von 19 auf 42 |
| Achondroplasie | FGFR3, ENST00000440486, ab Codon 372 | G wird zu A (GGG wird AGG, c.1138) |

Die Zahl der CAG-Wiederholungen im Huntington-Eintrag ist ein Beispiel, sie ist von Mensch zu Mensch verschieden. Die Texte zu den Krankheiten sind kurze Zusammenfassungen und kein medizinischer Rat.

Eigene Einträge lassen sich ergänzen. Felder: `name`, `beschreibung`, `sequenz`, optional `gen`, `lesebeginn` (Position ab 1, für Ausschnitte ohne Start-Codon), `erste_aminosaeure` (Nummer im ganzen Protein) und `krankheit` mit `mutation`, `folge` und `vererbung`. Arten von Mutationen: `tausch`, `loeschen`, `einfuegen`, `wiederholung`.

## Was vereinfacht ist

- Die Helix öffnet sich bei Transkription und Replikation nicht Base für Base. Enzyme sind durchscheinende Kugeln.
- Die mRNA wird nicht weiterverarbeitet (kein Spleißen). Gezeigt werden Ausschnitte der kodierenden Sequenz ohne Introns.
- Bei der Replikation wachsen beide neuen Stränge gleich schnell. In der Zelle entsteht einer davon in Stücken (Okazaki-Fragmente).
- Die Fehlerrate ist stark überhöht. In einer echten Zelle bleibt etwa ein Fehler pro Milliarde kopierter Basen.

## Aufbau

| Datei | Aufgabe |
| --- | --- |
| `scenes/main.tscn` | Hauptszene mit Kamera, Licht, Helix, den zwei Animationen und der Oberfläche |
| `scripts/main.gd` | Hält Sequenz und Verlauf, verbindet Oberfläche, Helix und Animationen |
| `scripts/dna_sequence.gd` | Sequenz, Gegenstrang, mRNA, Übersetzung in Aminosäuren |
| `scripts/codon_table.gd` | Der genetische Code und die chemischen Gruppen der Aminosäuren |
| `scripts/mutator.gd` | Erzeugt Mutationen, bestimmt ihren Typ, liefert die Erklärtexte |
| `scripts/helix_builder.gd` | Baut die 3D-Doppelhelix und ihre Markierungen |
| `scripts/expression_stage.gd` | Animation „Gen zu Protein“ |
| `scripts/replication_stage.gd` | Animation der Replikation |
| `scripts/shapes.gd` | Helfer für Kugeln, Zylinder, Beschriftungen |
| `scripts/orbit_camera.gd` | Drehen, Zoomen, Verschieben, Mitfahren |
| `scripts/ui.gd` | Bedienfeld und untere Leiste |
| `data/sequences.json` | Der Katalog |
| `tests/` | Automatische Tests für Logik und Szene |

## Tests

In PowerShell im Projektordner, mit dem Pfad zur eigenen Godot-Datei:

```powershell
& "C:\Pfad\zu\Godot_v4.7.2-stable_win64.exe" --headless --path . -s tests/test_logic.gd
& "C:\Pfad\zu\Godot_v4.7.2-stable_win64.exe" --headless --path . -s tests/test_scene.gd
```

Das Projekt muss dafür einmal im Editor geöffnet worden sein. Die Tests prüfen unter anderem jede Krankheit des Katalogs gegen bekannte Fakten, zum Beispiel dass 185delAG das BRCA1-Protein nach 38 Aminosäuren beendet.
