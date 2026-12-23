# iPad Orca 0.0.3

Dieses Projekt portiert einen Ausschnitt der OrcaSlicer-Geometrieberechnung
auf Swift und C++17. Es enthält Quellcode, eine kleine Testdatei, einen
Offline-Testbericht und ein Projekt für Xcode. Es enthält keine signierte App.

## Versionsziele

0.0.3 ist der dritte Prototyp. Für 0.1.0 muss die native App auf einem echten
iPad starten und ein Modell in Prepare zur Ansicht laden können. G-Code
und Druckerzugriff sind dafür keine Voraussetzung.

Das Ziel ist herstellerübergreifende FDM/FFF-Unterstützung mit eigenen
Druckerprofilen. Der A1 dient als erstes Testgerät. Die feste 256-mm-Grenze
muss dafür durch Profildaten ersetzt werden. Dateiexport, Netzwerkversand
und Überwachung werden je Modell getrennt geprüft.

## Erster Test auf dem Mac und dem iPad

1. ZIP auf dem Mac entpacken und den gesamten Ordner zusammenlassen.
   Xcode mit einem iOS-SDK verwenden, das die iPadOS-Version des Geräts unterstützt.
   Das Projekt setzt iPadOS 17 oder neuer voraus.
2. **iPadOrca.xcodeproj** öffnen. Das lokale Paket in iPadOrca.swiftpm/Core wird
   direkt eingebunden. Für diesen Weg ist Swift Playgrounds auf dem iPad überflüssig.
3. Im Projekt unter **Targets → iPadOrca → Signing & Capabilities** das eigene Team
   auswählen. Für einen privaten Test kann ein Personal Team verwendet werden.
   Die Bundle-ID org.example.ipadorca durch eine eigene eindeutige ID ersetzen.
4. iPad verbinden, dem Mac vertrauen, bei Bedarf Entwicklermodus auf dem iPad
   aktivieren und das iPad als Ziel auswählen. Mit **Run** (⌘R) starten.
5. In **Prepare** auf **Load test pyramid** tippen. A1 mit 0,4-mm-Düse und
   **0.20mm Standard @BBL A1** beibehalten, dann **Slice plate** antippen.
   Die 3D-Ansicht dient zur Kontrolle. Die Kamerabewegung beeinflusst den Schnitt nicht.
6. In **Preview** Schicht 50 einstellen. Erwartet werden 100 Schichten,
   Schnitthöhe 9,900 mm, Druckhöhe 10,000 mm und 102,010 mm² Querschnitt.
   Die drei Schaltflächen über der Grafik blenden die einzelnen Linienarten ein und aus.
   Über **Import → Import STL** lässt sich auch die beiliegende Pyramid.stl öffnen.

Optional im entpackten Ordner im Terminal mit `sh check-mac.sh` Tests und einen
unsignierten Gerätebuild starten. Das Skript nutzt zwei parallele Buildjobs und
benötigt vollständiges Xcode als aktives Entwicklerverzeichnis. Die Signierung
erfolgt erst in Xcode. Der Swift-Playgrounds-Fehler CurrentUser.txt wurde hier
nicht reproduziert oder behoben.

## Stand und Grenzen

- Lokal verarbeitete binäre und einfache ASCII-STL in mm. Eine Datei mit
  höchstens 32 MiB, 500.000 Dreiecken und 256 mm Ausdehnung je Achse.
  Dieser Größencheck ist keine Kollisions- oder Druckfreigabe.
- Identische Eckpunkte werden verbunden. Jede Kante muss von zwei entgegengesetzt
  orientierten Dreiecken genutzt werden. Keine automatische Reparatur oder
  Garantie für selbstschneidende Modelle. Offene Netze können abgewiesen werden.
- A1-Profile aus BBL 02.08.00.18 für Düsen mit 0,2 / 0,4 / 0,6 / 0,8 mm.
  29 wählbare Prozesse mit aufgelöster Vererbung. Es wirken die Höhen der
  ersten und weiteren Schichten, Höhenlimits, Wandanzahl und Linienbreiten.
  Filament-, Temperatur- und sonstige Prozesseinstellungen werden nicht angewandt.
- Die Z-Koordinaten beziehen sich auf die Modellunterkante. Die Schnittebene
  liegt in der Schichtmitte. Die Druckhöhe bezeichnet die Schichtoberkante.
  Unter **Quality → Precision** passt **Precise Z height** die letzten
  Schichten wenn möglich an die Modellhöhe an. Die Option ist anfangs aus.
  Die Schätzung des Wandvolumens berücksichtigt die jeweilige Schichtdicke. Grenzen des Testbuilds sind 100.000 mögliche
  Schnittsegmente pro Ebene, 12 Millionen insgesamt und 3 Millionen Ausgabepunkte.
- Geschlossene Querschnitte mit Löchern und angenäherte Wandmittellinien.
  Ein schmaler Bereich kann eine Kontur ohne Wand besitzen. Keine adaptive
  Wandbreite, Lückenfüllung, Stützen, Nahtwahl, Fahrwege oder Extrusion.
  Bei **0.20mm Standard @BBL A1** zeigt **Strength → Infill** eine Gyroid-Vorschau
  mit 0 bis 40 % Dichte. Die Testpyramide verwendet 15 %.
  **Strength → Top/bottom shells** zeigt die Profilwerte. Bei **Cube.stl**
  sind Schicht 1–3 unten und 96–100 oben massiv gefüllt. Die Vorschau zeigt
  offene Linien ohne Verbindungen und ohne Druckreihenfolge.
  Die berechnete Fläche beschreibt die Geometrie, nicht den Materialverbrauch.
- Kein druckbarer G-Code, keine 3MF-Projekte, keine AMS- oder Cloud-Verbindung,
  kein Druckauftrag. Device, Project und Calibration sind Platzhalter.
  Die Oberfläche ist ein Funktionstest, die grafischen Entwürfe sind nicht vollständig umgesetzt.
- Geprüft auf Linux x86_64 mit Swift 6.1.2 und Clang. SwiftUI und SceneKit
  erfordern ein Apple-SDK. Xcode-Build, Signierung, Gerätetest und Abgleich
  mit der vollständigen Desktop-Pipeline stehen aus.

## Reproduzierbare Tests

Die Datei iPadOrca-Test.html stellt je 100 vorberechnete Schichten von
Würfel und Pyramide ohne Netzwerkzugriff dar. Wenn eine Dateivorschau JavaScript
blockiert, ist nur Schicht 100 des Würfels sichtbar. In einem Browser mit JavaScript
lässt sich der Regler bewegen.

Im entpackten Ordner mit Swift 5.9 oder neuer und einem C++17-Compiler

    swift test --package-path iPadOrca.swiftpm/Core -c release -j 2
    swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck Pyramid.stl pyramid.json
    swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck Cube.stl cube.json
    python3 validation/report.py pyramid.json iPadOrca-Test.html cube.json

Der letzte Befehl überprüft alle Querschnitte der 20-mm-Pyramide anhand
der Formel A(z) = (20 − z)². Schicht 1 ergibt 396,01 mm² und Schicht 100
ergibt 0,01 mm². Schicht 100 ist zu schmal für die erste Wand.

iPadOrcaCheck akzeptiert auch eigene STL-Pfade. Der optionale zweite Pfad
erhält die Schichtdaten als JSON und wird überschrieben. Das HTML-Skript
ist für die Testpyramide und den Testwürfel ausgelegt.

Die XCTest-Fälle prüfen unter anderem Hohlräume, getrennte Körper,
koplanare Kanten, wandabhängige Versätze, alle A1-Prozesse, beide STL-Formate,
ungültige Netze sowie einen Hohlzylinder mit 160 Schichten in mehreren
Berechnungsblöcken. Zusätzlich prüft `sh validation/check-cpp.sh` die
C-Schnittstelle mit AddressSanitizer und UndefinedBehaviorSanitizer.

## Herkunft und Lizenz

Unabhängiger, modifizierter Port unter GNU AGPL v3, siehe LICENSE.txt.
Grundlage ist [OrcaSlicer, Commit 70c9b161](https://github.com/OrcaSlicer/OrcaSlicer/tree/70c9b1616166ebc3c307f94859e8b5a7bdce2d16)
von den OrcaSlicer-Mitwirkenden und den vorgelagerten Projekten.

- vendor.py extrahiert in Orca.inc die C++-Routinen für die Schichtplanung
  aus Slicing.cpp, die Schnitt- und Verbindungsroutinen aus TriangleMeshSlicer.cpp,
  die Abstands- und Volumenformeln aus Flow.cpp und Hilfsfunktionen aus libslic3r.h.
  Der Lock-Guard verwendet die C++-Standardbibliothek. Geometry.hpp stellt
  kleine Werttypen für diese Funktionen bereit und fängt fehlgeschlagene
  Annahmen als Fehler ab. Die Transformation ist die Identität.
- Slice.cpp implementiert die Indizierung, Prüfung der Kanten, Aufteilung in
  Blöcke und C-Schnittstelle. Für die Flächen wird die NonZero-Vereinigung
  der Konturen verwendet. Wandlinien entstehen durch konstante Versätze.
  Der Desktop-PerimeterGenerator, Print und GCode sind nicht eingebunden.
- Clipper2 von Angus Johnson stammt aus deps_src/clipper2 desselben Commits.
  Die unveränderten 2D-Quellen stehen unter der Boost Software License 1.0,
  siehe LICENSE-Clipper2.txt. Die A1-Daten sind ein Auszug aus resources/profiles/BBL.
- Die generierten Dateien sind enthalten. Nur zum Aktualisieren aus einem
  sauberen Checkout dieses Commits werden `python3 vendor.py /Pfad/zu/OrcaSlicer`
  und `python3 menus.py /Pfad/zu/OrcaSlicer` verwendet. Bei neueren Ständen
  müssen die Quellbereiche und Profilfelder erneut geprüft werden.
