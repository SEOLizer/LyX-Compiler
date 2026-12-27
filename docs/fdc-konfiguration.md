# Konfiguration als versionierter Snapshot (#3772)

Die Unit `std.fdc_config` hält zwei Grenzen mit `1 <= warn < fatal <= 8`.
Dazu kommen Revision, Schema, Einheit und Anwendungsbereich.

```
import std.fdc_config;

fn main(): int64 {
  var s: int64 := FdcCfgNeu(4, 8, "takte", "watchdog", FDC_CFG_NAECHSTE_PRUEFUNG);
  var e: int64 := FdcCfgAendern(s, "schema=1\nwarn=2\nfatal=3\nunit=takte\nscope=watchdog\n", 1);
  if (e != FDC_CFG_OK) { return e; }
  var c: int64 := FdcCfgAktuell(s);
  return FdcCfgWarn(c) * 10 + FdcCfgFatal(c) - 23;
}
```

## Änderung

`FdcCfgAendern(s, kandidat, erwartet)` arbeitet in vier Schritten.

1. Kandidat vollständig lesen. Jede Zeile ist `schlüssel=wert` und endet mit einem Zeilenumbruch.
   Die Schlüssel `schema`, `warn`, `fatal`, `unit` und `scope` stehen je genau einmal.
2. Beziehungen, Einheit, Anwendungsbereich und die erwartete Revision prüfen.
3. Den neuen Snapshot atomar veröffentlichen. Ein veröffentlichter Snapshot ändert sich nie.
4. Den Wechsel protokollieren (`FdcCfgProtokollAnzahl`, `FdcCfgProtokoll`).

Bei jedem Fehler bleibt der alte Stand. Ein Rückwechsel ist eine neue Änderung mit neuer Revision.
Ein Leser nimmt je Entscheidung einmal `FdcCfgAktuell` und liest beide Grenzen aus diesem Snapshot.

| Code | Ursache |
| --- | --- |
| `FDC_CFG_E_FELD` | Feld unbekannt, doppelt, fehlend oder Zeile abgeschnitten |
| `FDC_CFG_E_TYP` | Wert ist keine Zahl |
| `FDC_CFG_E_EINHEIT`, `FDC_CFG_E_SCOPE`, `FDC_CFG_E_SCHEMA` | passt nicht zum Speicher |
| `FDC_CFG_E_BEREICH` | `1 <= warn < fatal <= 8` verletzt |
| `FDC_CFG_E_REVISION` | die erwartete Revision ist nicht mehr aktuell |
| `FDC_CFG_E_AKTIV` | Änderung bei aktiven Vorgängen abgelehnt |
| `FDC_CFG_E_IO`, `FDC_CFG_E_DEFEKT` | Speichern oder Laden gescheitert |

## Laufende Vorgänge

Jeder Anwendungsfall wählt beim Anlegen genau eine Wirkung.

| Modus | Wirkung |
| --- | --- |
| `FDC_CFG_NAECHSTE_PRUEFUNG` | ein laufender Vorgang nimmt ab der nächsten Prüfung den neuen Stand |
| `FDC_CFG_NUR_NEUE` | ein laufender Vorgang behält den Stand vom Start |
| `FDC_CFG_ABLEHNEN_AKTIV` | die Änderung scheitert, solange ein Vorgang läuft |

Vorgänge melden sich mit `FdcCfgVorgangStart` und `FdcCfgVorgangEnde`.
`FdcCfgFuerPruefung` liefert den Snapshot für die nächste Prüfung.

## Persistenz

`FdcCfgPersistent(s, pfad)` speichert den Stand. Jede spätere Änderung wird vor der Veröffentlichung gespeichert:
`pfad.neu` schreiben, `fsync`, umbenennen.
`FdcCfgLaden` liefert den letzten vollständig gespeicherten Stand oder einen Fehler.
Eine Prüfsumme erkennt abgeschnittene oder veränderte Dateien. Sie schützt nicht vor Absicht.

## Grenzen

- Einheit und Anwendungsbereich haben 1 bis 255 Byte ohne Zeilenumbruch.
- Alte Snapshots gibt die Unit nicht frei. Jeder Wechsel belegt dauerhaft Speicher.
- Das Verzeichnis wird nach dem Umbenennen nicht synchronisiert.
  Nach einem Stromausfall kann der vorige Stand gelten.
- Zwei Prozesse dürfen dieselbe Datei nicht beschreiben.
- Geprüft auf x86-64 Linux.
