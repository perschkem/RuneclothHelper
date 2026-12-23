# RuneclothHelper

Ein kleines World-of-Warcraft-Addon für den ganzen Kreislauf: **Runecloth billig im Auktionshaus kaufen → zu Heavy Runecloth Bandages craften → beim Händler verkaufen.**
Es markiert günstige Angebote, rechnet jeden Kauf sofort aus, zeigt in einem Fenster, wie viel Runecloth du gerade hast, hat Buttons zum Craften und Verkaufen und führt eine Statistik pro Tag und pro Session.

Entwickelt für **WoW Forever** (Client 1.60.1, Interface `16001`). Das Addon gibt es auf **Deutsch und Englisch**. Standard ist die Sprache des Spiels, umstellen kannst du sie in den Einstellungen.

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
| **Preis/Stück** | Kaufpreis ÷ Menge. Grün, wenn innerhalb deiner Kaufgrenze, sonst rot. |
| **Craftzeit** | Menge × 1,5 s, angezeigt in h / min / s. |
| **Gewinn** | (Wert pro Stück × Menge) − Kaufpreis. Grün mit „+“, wenn du Gewinn machst, rot bei Verlust. |
| **g/h** | Gewinn pro Stunde Craftzeit. Vorzeichen nur bei Verlust (z. B. `7.2g/h` oder `-16.3g/h`). |

Gekauftes Runecloth wird sofort zum Briefkasten-Bestand dazugezählt, weil es ja per Post kommt.

### Übersichtsfenster
Ein verschiebbares Fenster im klassischen WoW-Dialog-Stil. Es öffnet sich nicht beim Einloggen, sondern nur, wenn

- du `/rc`, `/rch` oder `/runecloth` eingibst,
- du Heavy Runecloth Bandages craftest (einmal zu Beginn, nicht bei jedem Stück),
- im Auktionshaus Runecloth angezeigt wird (z. B. die Runecloth-Kaufseite oder Suchergebnisse mit Runecloth).

Schließt du es, bleibt es zu, bis einer dieser Fälle wieder eintritt. Die beiden letzten Fälle lassen sich in den Einstellungen abschalten.

Oben links sitzen zwei Icons: das **Zahnrad** öffnet die Einstellungen, das **Blatt** daneben die Statistik.

- **Session**: gekauft, ausgegeben, Ø-Preis pro Stück, Craftzeit, erwarteter Gewinn. Der Button „Neue Session“ beendet die laufende Session und fängt eine neue an.
- **Runecloth**: in den Taschen und im Briefkasten (jeweils mit Stapeln zu 20), zusammen, Craftzeit für alles, Eingabefeld für die Kaufgrenze
- **Heavy Runecloth Bandage**: Anzahl in den Taschen (mit Stapeln), Preis pro Stück, Gesamtwert, dazu zwei Buttons:
  - **„Start crafting (N)“** craftet aus allem Runecloth in den Taschen Bandages (N = wie viele möglich sind). Ist Erste Hilfe noch nicht offen, öffnet der erste Klick sie und der zweite startet. Während des Craftens zeigt er einen Countdown bis alles fertig ist, z. B. **„Crafting... 2min 15s“** (3 s pro Bandage). Bewegen oder Schließen des Erste-Hilfe-Fensters bricht ab. Hört das Craften aus irgendeinem Grund auf, merkt das Addon das nach ein paar Sekunden, schreibt in den Chat, wie viele fertig wurden, und der Button ist wieder bereit.
  - **„Alle Bandages verkaufen“** verkauft alle Heavy Runecloth Bandages aus deinen Taschen an den offenen Händler und ist nur aktiv, solange ein Händler offen ist. Danach steht im Chat, wie viele verkauft wurden.
- **Nach allem**: was herauskommt, wenn du alles Runecloth (Taschen + Briefkasten) zu Bandages craftest und alle Bandages verkaufst
  - *Bandages gesamt*: vorhandene + craftbare, z. B. `120 (40 + 80)`
  - *Erlös*: Bandages gesamt × Bandage-Preis
  - *Gold danach*: dein aktuelles Gold + Erlös

Der Briefkasten kann nur gelesen werden, solange er offen ist. Das Addon merkt sich darum den letzten Stand und zeigt dazu an, wie alt er ist, z. B. „240 (12 Stapel, vor 2 h)“.
Während du die Post leerst, steht im Fenster „öffne Post…“, bis sich nichts mehr ändert. So springen die Zahlen nicht hin und her.

### Statistik
Über das Blatt-Icon im Fenster oder `/rch stats`. Umschaltbar zwischen **Pro Tag** und **Pro Session**, neueste zuerst. Der heutige Tag und die laufende Session sind grün.

| Spalte | Inhalt |
|---|---|
| Tag / Session | Datum bzw. Beginn und Dauer der Session |
| Gekauft | gekauftes Runecloth |
| Ø Preis | durchschnittlicher Preis pro Stück |
| Ausgegeben | Gold für die Käufe |
| Gecraftet | gecraftete Heavy Runecloth Bandages |
| Verkauft (Erlös) | an Händler verkaufte Bandages und das Gold dafür, egal ob per Button oder von Hand |
| Erw. Gewinn | Wert pro Runecloth × Menge − Ausgegeben |
| g/h | erwarteter Gewinn pro Stunde Craftzeit, in den g/h-Farben aus den Einstellungen |

Unten steht die Gesamtzeile über alles. Mit dem Mausrad blätterst du, wenn es mehr Einträge gibt, als auf die Seite passen. Gespeichert werden die letzten 120 Tage und 100 Sessions. Eine neue Session beginnt beim Einloggen (nicht bei `/reload`) oder mit „Neue Session“. „Statistik löschen“ setzt alles zurück, nach einer Rückfrage.

### Einstellungen
Über das Zahnrad im Fenster oder `/rch config`.

- **Sprache**: Automatisch (Sprache des Spiels), Deutsch oder English. Gilt nach „Neu laden“.
- **Preise und Zeiten**: Kaufgrenze, Wert pro Runecloth für die Gewinnberechnung, Bandage-Preis (leer = Händlerpreis), Craftzeit pro Runecloth, Runecloth pro Bandage
- **g/h-Farben im Auktionshaus**: Farbe und Grenze für jede Stufe (Standard: rot bis 0, orange bis 2, gelb unter 5, grün darüber). Auf das Farbfeld klicken öffnet den Farbwähler. Dazu die Farbe der Zeilenmarkierung, auch mit Transparenz.
- **Ein / Aus**: Chatzeile nach jedem Kauf, Zeilenmarkierung im AH, g/h-Wert im AH, Fenster beim Craften öffnen, Fenster öffnen wenn im AH Runecloth kommt, gewonnene Auktionen zum Briefkasten zählen
- **Standard wiederherstellen** setzt alles außer der Sprache zurück.

Zahlen gehen mit Punkt oder Komma (`4.75` oder `4,75`). Enter übernimmt, Esc verwirft.

### Markierung im Auktionshaus
Runecloth-Angebote, deren Preis pro Stück innerhalb deiner **Kaufgrenze** liegt (Standard: **4s 75c**), werden hinterlegt.

- Das Addon durchsucht alle Listen im AH-Fenster und prüft die Daten jeder sichtbaren Zeile. Das gilt für die Suchergebnisse, die Kaufliste und auch für die Listen von **Auctionator**, sofern sie im AH-Fenster liegen.
- **g/h pro Zeile:** Jede Runecloth-Zeile zeigt außerdem, wie viel Gold pro Stunde Craften du verdienst, wenn du zu diesem Preis kaufst: (Wert pro Stück − Preis) ÷ Craftzeit × 3600. Die Farbe gilt nur für den Wert. Die Markierung der ganzen Zeile gibt es weiterhin nur bis zur Kaufgrenze. Bei 5s Wert und 1,5 s Craftzeit sind das für 4s 77c etwa `+5.5g/h`.

**Kaufen:** Runecloth im AH suchen, in der Preisliste rechts auf die **letzte markierte Zeile** klicken. Blizzard trägt die Menge bis dahin selbst ein. Dann **Buy** klicken.

> In WoW Forever ist Kaufen (`StartCommoditiesPurchase`) für Addons gesperrt, auch nach deinem eigenen Klick. Das Spiel meldet dann „Interface action failed because of an AddOn“. Darum kauft das Addon nicht selbst und wählt auch nichts in Blizzards Kauffenster vor, sonst würde Blizzards Buy-Button ebenfalls blockiert.

Wenn etwas nicht markiert wird, hilft `/rch ah` bei offenem AH. Der Befehl zeigt, welche Listen gefunden wurden und welche Daten in ihren Zeilen stecken.

---

## Installation

1. Unter **Releases** (rechts auf der Repo-Seite) die neueste `RuneclothHelper-x.y.z.zip` herunterladen.
2. Das ZIP nach `<WoW Forever>\Interface\AddOns\` entpacken. Danach gibt es

   ```
   <WoW Forever>\Interface\AddOns\RuneclothHelper\RuneclothHelper.toc
   ```

3. WoW starten. Bei einem Update reicht `/reload`, außer es sind Dateien dazugekommen oder weggefallen: dann WoW einmal neu starten.

Alternativ geht auch **Code → Download ZIP**. Dann heißt der Ordner `RuneclothHelper-main` und muss in `RuneclothHelper` umbenannt werden.

---

## Befehle

`/rc`, `/rch` und `/runecloth` funktionieren alle gleich. Falls `/rc` bei dir den Bereitschaftscheck startet, nimm `/rch`.

| Befehl | Wirkung |
|---|---|
| `/rch` | Fenster ein-/ausblenden |
| `/rch stats` | Statistikseite |
| `/rch config` | Einstellungen |
| `/rch test` | Beispielkauf durchrechnen (zählt nicht in die Statistik) |
| `/rch ah` | Diagnose zum Auktionshaus: bei offenem AH eingeben, zeigt die gefundenen Listen und ihre Zeilendaten |
| `/rch debug` | zeigt im Chat, welche Auktionszeilen ankommen und welche erkannt werden (nur in Hauptstädten) |
| `/rch hilfe` | alle Befehle |

---

## Gespeicherte Daten

Einstellungen, Statistik (Tage, Sessions, Gesamt), Fensterpositionen und der letzte Briefkasten-Stand (pro Charakter) liegen in der SavedVariable `RuneclothHelperDB`.

---

## Technische Notizen

- Texte stehen in `Locales.lua` (Deutsch und Englisch).
- Kaufzeilen werden sowohl über das Ereignis `CHAT_MSG_SYSTEM` als auch direkt aus den Chatfenstern gelesen, weil in WoW Forever ein anderes Addon die Zeile in den Chat schreiben kann. Doppelte Zeilen, z. B. in mehreren Chatfenstern, werden nur einmal gezählt.
- Der Chat wird nur in den sechs Hauptstädten gelesen (Stormwind, Ironforge, Darnassus, Orgrimmar, Thunder Bluff, Undercity). Auktionen, deren Gewinn-Meldung woanders ankommt, z. B. unterwegs oder in Gadgetzan, Booty Bay und Everlook, werden nicht gezählt.
- Gecraftete Bandages zählt das Addon über den erfolgreichen Craft-Zauber. Verkäufe erkennt es daran, dass bei offenem Händler die Zahl der Bandages in den Taschen sinkt.
- Item-Infos werden über `C_Item` abgefragt und sind abgesichert, weil das alte globale `GetItemInfo` in WoW Forever fehlschlägt.
