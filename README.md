# Lumen Slash

VR-Rhythmusspiel in Godot 4.8. Zum Starten in der Brille siehe [README_VR.md](README_VR.md).

> **Transparenz:** Dieses Spiel wurde mit Hilfe von KI gemacht (Claude Code). Oder wie man heute sagt: feinster KI-Slop. 🤖

## Installieren auf der Steam Frame

[![Install with FrameDrop](docs/install-with-framedrop.svg)](https://framedropvr.com/install?manifest=https%3A%2F%2Fraw.githubusercontent.com%2FKritz0%2Flumen-slash%2Fmain%2Flumen-slash.json)
[![Install with FramePort](https://cdn.jsdelivr.net/gh/spoopyghosty0/frameport@main/docs/badges/install-with-frameport-animated.svg)](https://frameport.app/install?manifest=https%3A%2F%2Fraw.githubusercontent.com%2FKritz0%2Flumen-slash%2Fmain%2Flumen-slash.json)

Beide brauchen die jeweilige App auf dem PC und eine einmal gekoppelte Brille. Ohne App: das ZIP aus dem
[neuesten Release](https://github.com/Kritz0/lumen-slash/releases/latest) laden.

Im Spiel holt der Knopf **Update** (links im Menü) spätere Versionen direkt von GitHub.

Mit **Beta version: on** darüber kommt stattdessen die Beta mit neuen Funktionen (Branch `beta`); mit
**off** geht es zurück zur stabilen Version.

## Aus dem Quellcode starten
Im Editor `scenes/main.tscn` öffnen (das ist auch die Hauptszene). Nach dem ersten Kopieren auf einen
anderen Rechner das Projekt einmal im Editor öffnen, damit Godot die Klassen einliest.

## Wo ist was?

| Ordner | Inhalt |
|---|---|
| `scenes/` | alles, was man sieht: Welt, Spieler, Säbel, Blöcke, Effekte, Menüs |
| `scripts/` | die Logik, ein Skript je Aufgabe |
| `assets/` | Materialien, Meshes, Texturen, Button- und Panel-Stile |
| `shaders/` | Shader für Glasblöcke, Wände, Laufbahn, Staub, Nebel, Anzeige-Ring, Sturmhimmel |
| `tests/` | Funktionstest und Durchlauf aller Maps ohne Brille |
| `testmap/` | Skript, das zwei Test-Songs erzeugt |
| `tools/` | Helfer für die SteamVR-Tastatur am PC, Release-Skript |
| `frame/` | Helfer für die SteamVR-Tastatur auf der Steam Frame |

### Skripte

| Datei | Aufgabe |
|---|---|
| `main.gd` (`Game`) | Spielablauf: Menü, Start, Pause, Ergebnis, Reihenfolge je Frame |
| `config/const.gd` | feste Werte: Größen, Zeitfenster, Abstände |
| `config/settings.gd` | Optionen, Säbel-Kalibrierung, Highscores (Autoload `Settings`) |
| `config/palette.gd` | Farben (Autoload `Palette`) |
| `chart/` | Song wählen, Map in Objekte umrechnen, Timing, Easing |
| `gameplay/` | Blöcke und Wände im Flug, Treffer, Punkte, Mod-Bewegungen |
| `player/` | Kopf, Hände, Säbel, Spuren, Vibration |
| `world/` | Tunnel, Lichtshow, eigene Bühnen von Mods |
| `effects/`, `audio/` | Funken und Splitter, Musik und Geräusche |
| `ui/` | ein Skript je Menüteil, dazu HUD und Texteingabe |
| `library/` | BeatSaver, Downloads, Maps und Lichtsignale lesen, Mod-Daten |
| `debug/` | Startschalter zum Testen |

`Game` ist der Knoten `Main`. Jeder andere Teil holt ihn sich so:

```gdscript
@onready var game: Game = Game.instance
# danach z. B. game.tally.score, game.player.sabers, game.song_t
```

## Typische Änderungen

**Aussehen eines Blocks oder Säbels:** `scenes/notes/*.tscn` bzw. `scenes/player/saber.tscn` öffnen und
Mesh oder Material tauschen. Die Kinder `Body` und `Mark` (beim Säbel `Blade` und `Guard`) müssen so
heißen. Andere Block-Szenen kann man am Knoten `Playfield` in `main.tscn` eintragen.

**Farben und Licht:** Materialien in `assets/materials/`, Himmel und Nebel in `assets/environments/`.
Während des Spiels überschreibt die Lichtshow Farbe und Helligkeit der beleuchteten Teile.

**Neue Deko:** In `scenes/world/world.tscn` unter `Tunnel/Content` einfügen. Soll sie auf die Lichtshow
reagieren, den Knoten in eine der Gruppen `light_0` bis `light_4` stecken. Ringe, Balken, Stäbe und
Masten wandern auf den Spieler zu; Anzahl und Schleifenlänge stehen in `world/world.gd`
(`_scroll_scenery`), bei mehr Teilen also dort mitändern.

**Menü:** Die Teile liegen einzeln in `scenes/ui/`. Knöpfe, die ein Skript benutzt, haben einen
eindeutigen Namen (`%Name`). Verschieben ist frei, beim Umbenennen das Skript anpassen.

**Neue Option:**
1. Variable in `config/settings.gd` anlegen und in `load_settings` und `save_settings` eintragen.
2. Knopf oder Regler in `scenes/ui/options_panel.tscn` einfügen, mit eindeutigem Namen.
3. In `ui/options_panel.gd` verbinden (`_ready`), bei Reglern auch in `load_values`.

## Testen ohne Brille

```powershell
& "tests\run_tests.ps1"
```

Ein Fenster läuft etwa eineinhalb Minuten; am Ende steht `CHECK finished: ... 0 failed`. Der Test braucht
die beiden Test-Songs im Maps-Ordner (`%APPDATA%\Godot\app_userdata\Lumen Slash\maps`); sie werden mit
`testmap/make_testmap.py` erzeugt (braucht Python). Ein Teil prüft
BeatSaver und braucht Internet.

Weitere Schalter für den Spielstart (hinter `--`): `--vr-sim`, `--autoplay`, `--song=`, `--diff=`,
`--quit-after=`, `--shot=`, `--pl-test`.

`tests\run_map_sweep.ps1` spielt jede installierte Map in jeder Schwierigkeit im Schnelldurchlauf durch.

Was sich je Version geändert hat, steht in [CHANGELOG.md](CHANGELOG.md).

## Neue Version veröffentlichen

```powershell
& "tools\make_release.ps1" -Version 1.0.1 -Publish
```

Das baut den Frame-Build, schreibt `lumen-slash.json` (Version, Adresse, Prüfsumme), lädt das ZIP als
GitHub-Release hoch und schiebt den Stand ins Repository. Ohne `-Publish` wird nur gebaut. Braucht Godot
samt Linux-ARM64-Exportvorlage unter `C:\Tools\Godot4.8`.

## Lizenz

[MIT](LICENSE)
