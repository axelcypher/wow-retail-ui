# Retail UI

Eine UI-Suite für **World of Warcraft Retail** (Midnight, Interface `120107`): ein Kern-Addon,
nachladbare Optionen und Module als eigene Addons. Das Gegenstück für WoW Forever ist
[wow-forever-ui](https://github.com/axelcypher/wow-forever-ui); Kern, Optionsfenster, Positionen
und Sichtbarkeit sind von dort übernommen.

## Aufbau

| Ordner | Zweck |
|---|---|
| `RetailUI/` | Kern: Datenbank (AceDB), Modulsystem, Positionen im Bearbeitungsmodus (LibEditMode), Profilwechsel nach Spezialisierung, Oberfläche im Blizzard-Stil |
| `RetailUI_Options/` | Inhalt des Optionsfensters, `LoadOnDemand`, lädt erst bei `/rui` |
| `RetailUI_Fader/` | Modul „Sichtbarkeit“: blendet Blizzard- und Addon-Fenster je nach Situation weich ein und aus |
| `RetailUI_ResourceBar/` | Modul „Ressourcenleiste“: Primär- und Klassenressource im Stil des Spielerrahmens, frei verschiebbar |
| `tools/` | Hilfsskripte für die Entwicklung (nicht im Paket) |

Alle Suite-Addons landen beim Paketieren als eigene Ordner in **einer** Zip (`move-folders` in
`.pkgmeta`). Die Unter-Addons tragen `## Group: RetailUI` und erscheinen in der Addon-Liste
eingerückt unter dem Kern.

## Ressourcenleiste

Eine eigene Leiste, die man im Bearbeitungsmodus (Esc > Bearbeitungsmodus) oder in den Optionen
platziert. Sie sieht aus wie die Manaleiste und die Klassenleisten des Spielerrahmens, weil sie
Blizzards eigene Bausteine aus `Blizzard_UnitFrame/Mainline` nutzt:

- **Primärressource:** Atlas `UI-HUD-UnitFrame-Player-PortraitOn-Bar-<Typ>` aus `PowerBarColor`
  (Mana, Wut, Energie, Fokus, Runenmacht) bzw. die Sonder-Atlanten für Wahnsinn, Mahlstrom, Zorn,
  Astrale Macht und Schmerz. Dazu die Maske mit den abgerundeten Enden, der Spark, das Aufleuchten
  bei Gewinn und Verbrauch (`BuilderSpenderFrame`, CVars `showBuilderFeedback` und
  `showSpenderFeedback`) und der Puls bei voller Ressource im Kampf (`FullResourcePulseFrame`).
- **Klassenressource** darunter, aus Blizzards Einzel-Vorlagen samt ihren Animationen:
  Combopunkte (Schurke, Druide in Katzengestalt), Heilige Kraft (Paladin), Runen (Todesritter),
  Essenz (Rufer), Seelensplitter (Hexenmeister), Arkane Ladungen (Arkan) und Chi (Windläufer).

Blizzards komplette Klassenleisten (`ClassResourceBarTemplate`, `PaladinPowerBarFrameTemplate`,
`RuneFrameTemplate`) werden nicht benutzt: Sie melden sich beim Spielerrahmen an und würden ihn
tainten. Den Halter der Heiligen Kraft baut `RetailUI_ResourceBar/Templates.xml` mit denselben
Atlanten und Animationen nach.

### Secret values (Midnight)

Primärressourcen sind für Addons im Kampf „secret“: Die Leiste bekommt den Wert und zeigt ihn an
(`SetValue`, `SetText` und `SetAlpha` nehmen secrets an), aber Addon-Code darf damit nicht rechnen
oder vergleichen. Deshalb:

- Spark und Voll-Puls laufen über Kurven (`C_CurveUtil`, `UnitPowerPercent`), die das secret
  Füllverhältnis direkt in eine Deckkraft umsetzen. Der kurze Spike beim Erreichen des Maximums
  fällt im secret Zustand weg, der Puls selbst bleibt.
- Das Aufleuchten bei Gewinn und Verbrauch erscheint nur, solange der Wert nicht secret ist.
- Sekundärressourcen (Combopunkte, Runen usw.) sind nie secret, dort läuft alles wie im Original.

Optionen: Skalierung, Breite, Höhe, Text (keiner, Wert, Prozent, beides), weiches Füllen,
Deckkraft des Hintergrunds, Klassenressource an/aus und ihr Abstand zur Leiste.

## Befehle im Spiel

- `/rui` oder `/retailui`: Optionen öffnen

## Entwicklung

```bash
tools/fetch-libs.sh                    # Ace3 und LibEditMode in die Libs-Ordner holen
tools/build.sh                         # Paket lokal bauen (.release/, ohne Upload)
```

Zum Testen im Spiel die Addons per Junction in den AddOns-Ordner verlinken (PowerShell):

```powershell
.\tools\link-addons.ps1 -AddOnsPath "E:\World of Warcraft\_retail_\Interface\AddOns"
```

Neues Modul: eigener Ordner `RetailUI_<Name>/` mit TOC (`## Dependencies: RetailUI`,
`## Group: RetailUI`), Modul über `RetailUI:NewSuiteModule("<Name>", ...)`, Optionen über
`GetOptions()`, eigene Elemente über `RetailUI.Positions:Register(...)`. Den Ordner in `.pkgmeta`
(`move-folders`) und `tools/link-addons.ps1` eintragen.

## CI und Release

CI-Standard WoW (GitHub-hosted Runner, ein neuer Lauf bricht den laufenden ab):

| Ereignis | Was passiert |
| --- | --- |
| PR gegen `dev` oder `main`, Push auf `dev`/`main` | luacheck mit den WoW-Globals, TOC-Check (`## Interface` gesetzt, `## Version` vorhanden, dazu `tools/check-toc.py`), Offline-Tests aus `tools/tests/`, Testpaket per BigWigs-Packager als Artefakt des Laufs (PR und `dev`) |
| Tag `v*` auf `main` | TOC-Check gegen den Tag, Packager baut die Zip mit den Bibliotheken aus `.pkgmeta` und legt ein GitHub-Release mit dem Abschnitt aus `CHANGELOG.md` an |

Beides steckt im zentralen WoW-Workflow aus [ci-workflows](https://github.com/axelcypher/ci-workflows) (`wow-addon.yml`), den `.github/workflows/ci.yml` aufruft.

Feature-PRs gehen nach `dev`, `main` bekommt nur PRs aus `dev`. Uploads zu CurseForge oder Wago
gibt es nicht. Lokal prüfen:

```bash
luacheck .
python tools/check-toc.py
```

Ohne lokales luacheck geht es per Docker:

```bash
docker run --rm -v "$PWD:/data" -w /data ghcr.io/lunarmodules/luacheck:latest .
```

Die WoW-Globals für luacheck stehen in `tools/luacheck/wow_globals.lua` (aus
[Ketho/BlizzardInterfaceResources](https://github.com/Ketho/BlizzardInterfaceResources), Branch
`live`). Neu erzeugen mit `python tools/luacheck/update-wow-globals.py`; was dort fehlt, steht als
Ergänzung in `.luacheckrc`.

## Lizenz

GPL-3.0-or-later, siehe `LICENSE`. Die eingebetteten Bibliotheken haben eigene Lizenzen.
