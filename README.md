# RuneclothHelper

Ein kleines World-of-Warcraft-Addon für alle, die Runecloth im Auktionshaus kaufen und zu **Heavy Runecloth Bandages** verarbeiten.
Es rechnet jeden Kauf sofort aus, zeigt in einem Fenster, wie viel Runecloth du gerade hast, und sagt dir, ob sich das Ganze lohnt.

Entwickelt für **WoW Forever** (Client 1.60.1, Interface `16001`).

---

## Funktionen

### Kauf-Auswertung im Chat
Sobald du eine Runecloth-Auktion gewinnst, z. B.

```
You won an auction for [Runecloth]x86 for 4g 88s 48c
```

schreibt das Addon eine kompakte Zeile in den Chat:

```
RuneclothHelper: 5s 68c/Stück, Craftzeit 2min 9s, Gewinn: -58s 48c, -16.3g/h
```

| Wert | Bedeutung |
|---|---|
| **Preis/Stück** | Kaufpreis ÷ Menge. Grün, wenn unter deiner Preisgrenze, sonst rot. |
| **Craftzeit** | Menge × 1,5 s, angezeigt in h / min / s. |
| **Gewinn** | (Wert pro Stück × Menge) − Kaufpreis. Grün mit „+“, wenn du Gewinn machst, rot bei Verlust. |
| **g/h** | Gewinn pro Stunde Craftzeit. |

Gekauftes Runecloth wird sofort zum Briefkasten-Bestand dazugezählt, weil es ja per Post kommt.

### Übersichtsfenster
Ein verschiebbares Fenster im klassischen WoW-Dialog-Stil:

- **Session**: gekauft, ausgegeben, Ø-Preis pro Stück, Craftzeit, erwarteter Gewinn, dazu der Button „Session zurücksetzen“
- **Runecloth**: in den Taschen, im Briefkasten, zusammen, Craftzeit für alles
- **Heavy Runecloth Bandage**: Anzahl in den Taschen, Preis pro Stück, Gesamtwert, dazu der Button **„Alle Bandages verkaufen“**. Er verkauft alle Heavy Runecloth Bandages aus deinen Taschen an den offenen Händler und ist nur aktiv, solange ein Händler offen ist. Danach steht im Chat, wie viele verkauft wurden.
- **Nach allem**: was herauskommt, wenn du alles Runecloth (Taschen + Briefkasten) zu Bandages craftest und alle Bandages verkaufst
  - *Bandages gesamt*: vorhandene + craftbare, z. B. `120 (40 + 80)`
  - *Erlös*: Bandages gesamt × Bandage-Preis
  - *Gold danach*: dein aktuelles Gold + Erlös

Der Briefkasten kann nur gelesen werden, solange er offen ist. Das Addon merkt sich darum den letzten Stand und zeigt dazu an, wie alt er ist, z. B. „(vor 2 h)“.
Während du die Post leerst, steht im Fenster „öffne Post…“, bis sich nichts mehr ändert. So springen die Zahlen nicht hin und her.

### Markierung im Auktionshaus
Runecloth-Angebote, deren Preis pro Stück innerhalb deiner **Kaufgrenze** liegt (Standard: **4s 75c**), werden grün hinterlegt.

- **Neues Auktionshaus** (WoW Forever): Das Addon durchsucht alle Listen im AH-Fenster und prüft die Daten jeder sichtbaren Zeile. Das gilt für die Suchergebnisse, die Kaufliste und auch für die Listen von **Auctionator**, sofern sie im AH-Fenster liegen.
- **g/h pro Zeile:** Jede Runecloth-Zeile zeigt außerdem, wie viel Gold pro Stunde Craften du verdienst, wenn du zu diesem Preis kaufst: (Wert pro Stück − Preis) ÷ Craftzeit × 3600. Grün heißt Gewinn, rot Verlust. Bei 5s Wert und 1,5 s Craftzeit sind das für 4s 77c etwa `+5.5g/h`.
- **Klassisches Auktionshaus** (Browse-Tab): wird ebenfalls unterstützt. Dort steht zusätzlich der Preis pro Stück unter dem Namen.

### Such-Button und Kaufgrenze
Über dem Auktionshaus-Fenster (rechts oben) erscheint ein Button mit dem Eingabefeld *Kaufgrenze (Silber)* daneben (Standard: **4s 75c**).

- **Klick auf den Button** sucht Runecloth im AH. Danach zeigt er, wie viel du bis zur Kaufgrenze bekommst, soweit dein Gold reicht, z. B. `19x bis 4s 75c für 90s 25c - neu suchen`. Der nächste Klick sucht wieder neu.
- **Kaufen:** In der Preisliste rechts auf die **letzte grüne Zeile** klicken. Blizzard trägt die Menge bis dahin selbst ein. Dann Blizzards **Buy** klicken.
- **Kaufgrenze einstellen:** Wert ins Feld eintragen, z. B. `4.75` oder `4,5`, und mit Enter bestätigen. Esc verwirft die Eingabe. Die Grenze wird gespeichert und gilt sofort.
- **Tastenbelegung:** *Optionen → Tastenbelegung → AddOns → RuneclothHelper → „Runecloth suchen“.*

Eigene Auktionen zählen nicht mit. Suchst du Runecloth über das normale AH oder Auctionator, übernimmt der Button die Ergebnisse direkt.

> **Warum kauft der Button nicht selbst?** In WoW Forever ist Kaufen (`StartCommoditiesPurchase`) für Addons gesperrt, auch nach deinem eigenen Klick. Das Spiel meldet dann „Interface action failed because of an AddOn“. Gekauft wird darum immer über Blizzards eigenen Buy-Button. Mit externen Klick-Programmen nachzuhelfen verstößt gegen die Nutzungsbedingungen.

Wenn etwas nicht markiert wird, hilft `/rch ah` bei offenem AH. Der Befehl zeigt, welche Listen gefunden wurden und welche Daten in ihren Zeilen stecken.

---

## Installation

1. Lade das Repo herunter (**Code → Download ZIP**) oder klone es.
2. Lege den Ordner nach

   ```
   <WoW Forever>\Interface\AddOns\RuneclothHelper\
   ```

   Darin müssen direkt `RuneclothHelper.toc` und `RuneclothHelper.lua` liegen. Falls der Ordner beim ZIP-Download `RuneclothHelper-main` heißt, benenne ihn in `RuneclothHelper` um.
3. Starte WoW oder gib `/reload` ein.

---

## Befehle

`/rch` und `/runecloth` funktionieren beide.

| Befehl | Wirkung |
|---|---|
| `/rch` | Fenster ein-/ausblenden |
| `/rch hilfe` | alle Befehle mit aktuellen Einstellungen anzeigen |
| `/rch grenze 4.75` | Kaufgrenze in Silber: bis hier wird im AH grün markiert, der Such-Button rechnet damit (`/rch kaufgrenze` geht auch) |
| `/rch wert 5` | Wert pro Runecloth für die Gewinnberechnung (in Silber) |
| `/rch zeit 1.5` | Craftzeit pro Stück in Sekunden |
| `/rch verband 12` | Wert einer Heavy Runecloth Bandage (in Silber) |
| `/rch verband auto` | wieder den Händlerpreis aus dem Spiel verwenden |
| `/rch stoff 2` | wie viel Runecloth eine Heavy Runecloth Bandage braucht (Standard: 2) |
| `/rch stats` | Einkäufe dieser Session und insgesamt |
| `/rch reset` | Statistik zurücksetzen |
| `/rch test` | Beispielkauf durchrechnen (zählt nicht in die Statistik) |
| `/rch debug` | zeigt im Chat, welche Auktionszeilen ankommen und welche erkannt werden |
| `/rch ah` | Diagnose zum Auktionshaus: bei offenem AH eingeben, zeigt die gefundenen Listen und ihre Zeilendaten |

Kommazahlen gehen mit Punkt oder Komma (`4.5` oder `4,5`).

---

## Gespeicherte Daten

Einstellungen, Gesamtstatistik, Fensterposition und der letzte Briefkasten-Stand (pro Charakter) liegen in der SavedVariable `RuneclothHelperDB`.

---

## Technische Notizen

- Kaufzeilen werden sowohl über das Ereignis `CHAT_MSG_SYSTEM` als auch direkt aus den Chatfenstern gelesen, weil in WoW Forever ein anderes Addon die Zeile in den Chat schreiben kann. Doppelte Zeilen, z. B. in mehreren Chatfenstern, werden nur einmal gezählt.
- Fehlen in der Zeile Menge oder Preis, nimmt das Addon die Werte vom zuletzt getätigten Sofortkauf.
- Item-Infos werden über `C_Item` abgefragt und sind abgesichert, weil das alte globale `GetItemInfo` in WoW Forever fehlschlägt.
