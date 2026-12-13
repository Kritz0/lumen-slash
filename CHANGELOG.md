# Changelog

## 1.1.1 Beta (gegenüber 1.1.0)

### Bild
- Schärfer: Auf der Steam Frame wird in der Auflösung der Displays gerechnet (2160 Pixel je Auge) mit
  MSAA 4x.
- Neuer ziehender Nebel in der Ferne. Die Bahn davor bleibt frei.
- Blöcke, Pfeile und Punkte bleiben auch weit hinten klar; ferne Blöcke sind dunkler.
- Die weißen Sternenpartikel sind wieder da. Sie waren seit 1.0.0 unsichtbar.
- Glattere Schrift im Menü.

### Anzeigen beim Spielen
- Die Anzeige folgt dem Kopf: Combo und Punkte links, Multiplikator im Ring rechts, Lebensleiste unten.
- Die Punkte eines Blocks fließen in den Punktestand, statt über dem Block zu schweben.
- Schwierigkeit, Rang und Trefferquote stehen nicht mehr mitten im Spiel.

### Maps
- Version-4-Maps: fehlende Bögen werden angezeigt.
- Eigene Farben einer Map werden verwendet.
- Eigene Namen für Schwierigkeiten werden auch in neueren Maps gelesen.
- Große Mod-Maps: keine endlosen Fehlermeldungen mehr und deutlich weniger Rechenzeit.

### Steam Frame
- Das SteamVR-Dashboard wird beim Start nur noch 3-mal statt 13-mal geschlossen.

### Für Entwickler
- Code aufgeteilt: Wände, Bögen, BeatSaver-Zugriff, Map- und Licht-Leser und Teststart haben eigene
  Skripte.
- Neuer Test, der alle installierten Maps durchspielt (`tests\run_map_sweep.ps1`).
