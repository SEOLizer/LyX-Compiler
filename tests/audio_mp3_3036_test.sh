#!/usr/bin/env bash
# #3036/#3037/#3038: std.audio — mpg123-Fehlercodes, FFI-Rueckgabebreiten und
# MP3Parse.
#
# Drei Befunde mit einer gemeinsamen Eigenschaft: jeder machte aus einem
# normalen Zustand still ein falsches Ergebnis.
#
#  #3036 MPG123_NEED_MORE stand auf -2 und MPG123_NEW_FORMAT auf -3. Die
#        Bibliothek nennt diese beiden Zahlen selbst "unknown error code";
#        richtig sind -10 und -11. AudioPlayMP3 hielt damit den normalen
#        Einstiegszustand des Dekoders fuer einen Fehler.
#  #3037 Die Bindings deklarierten `: int64`, obwohl die C-Funktionen `int`
#        liefern. Eine C-Funktion mit int-Rueckgabe schreibt nur eax; die
#        oberen 32 Bit von rax bleiben, was sie waren. -1 kam als 4294967295
#        an, und jeder Vergleich gegen eine negative Fehlerkonstante traf nie.
#        Der Compiler erweitert korrekt, SOBALD die Breite dasteht (#1607) --
#        gefehlt hat sie in der Unit, nicht im Compiler.
#  #3038 MP3Parse las die ID3v2-Groesse an Byte 4..7 statt 6..9 und
#        gewoehnlich big-endian statt synchsafe, fiel auf erfundene 9000
#        zurueck (Suchstart hinter dem Dateiende), setzte den Frame-Header
#        byteverkehrt zusammen und schrieb Debug-Ausgaben auf stdout.
#
# Gemessen wird der WERT und die WIRKUNG, nicht das Vorhandensein: die
# Fehlercodes werden gegen die Bibliothek selbst gehalten
# (mpg123_plain_strerror), die Breiten an einem echten Fehlerrueckgabewert,
# und MP3Parse an einer Datei, deren Kennwerte ffprobe unabhaengig nennt.
# Beide Seiten: die richtigen Codes muessen benannt sein UND die falschen
# muessen von der Bibliothek als unbekannt gemeldet werden.
#
# VORAUSSETZUNGEN werden gemessen, nicht vorausgesetzt (#1933): ohne
# libmpg123 entfaellt der Bibliotheksteil, ohne ffmpeg der Dateiteil; beides
# wird laut gesagt statt als Defekt gemeldet. Kein Teil braucht eine
# Soundkarte -- es wird nichts abgespielt.
#
# Alle Laeufe stehen unter `ulimit -v`.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

echo "--- std.audio: mpg123-Codes, FFI-Breiten, MP3Parse (#3036/#3037/#3038) ---"

LIB=""
for c in /usr/lib/x86_64-linux-gnu/libmpg123.so.0 /usr/lib/libmpg123.so.0 /lib/x86_64-linux-gnu/libmpg123.so.0; do
  [ -f "$c" ] && LIB="$c" && break
done

# ── Teil 1: Die Fehlercodes gegen die Bibliothek selbst ──────────────────────
# mpg123_plain_strerror(n) benennt jeden gueltigen Code und sagt bei jedem
# anderen "I have no idea - an unknown error code!". Damit ist die Frage
# entscheidbar, ohne einen Header zu haben.
if [ -z "$LIB" ]; then
  echo "SKIP libmpg123 nicht installiert -- Teil 1 und 2 entfallen"
else
  cat > "$TMP/codes.lyx" <<'EOF'
unit main;
import std.io;
import std.audio.mpg123;
@capabilities([system.ffi])
extern fn mpg123_plain_strerror(code: int64): pchar link "libmpg123.so.0";
fn zeig(name: pchar, code: int64) {
  PrintStr(name); PrintStr("="c); PrintInt(code);
  PrintStr(" -> "c); PrintStr(mpg123_plain_strerror(code)); PrintStr("\n"c);
}
fn main(): int64 {
  zeig("NEED_MORE"c, MPG123_NEED_MORE);
  zeig("NEW_FORMAT"c, MPG123_NEW_FORMAT);
  zeig("DONE"c, MPG123_DONE);
  zeig("ERROR"c, MPG123_ERROR);
  // Gegenseite: die beiden frueher eingetragenen Zahlen MUESSEN unbekannt sein.
  zeig("frueher_NEED_MORE"c, 0 - 2);
  zeig("frueher_NEW_FORMAT"c, 0 - 3);
  return 0;
}
EOF
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/codes.lyx" -o "$TMP/codes" >"$TMP/codes.log" 2>&1); then
    (ulimit -v 4000000; "$TMP/codes") > "$TMP/codes.out" 2>&1
    for n in NEED_MORE NEW_FORMAT DONE ERROR; do
      zeile="$(grep "^$n=" "$TMP/codes.out")"
      if [ -z "$zeile" ]; then
        nok "$n wird ausgegeben" "keine Zeile"
      elif echo "$zeile" | grep >/dev/null -c "unknown error code"; then
        nok "$n ist ein Code, den libmpg123 kennt" "$zeile"
      else
        ok "$n ist ein Code, den libmpg123 kennt ($zeile)"
      fi
    done
    # Die Werte selbst, damit ein spaeterer Dreher auffaellt.
    grep -q "^NEED_MORE=-10 " "$TMP/codes.out" \
      && ok "NEED_MORE ist -10" \
      || nok "NEED_MORE ist -10" "$(grep '^NEED_MORE=' "$TMP/codes.out")"
    grep -q "^NEW_FORMAT=-11 " "$TMP/codes.out" \
      && ok "NEW_FORMAT ist -11" \
      || nok "NEW_FORMAT ist -11" "$(grep '^NEW_FORMAT=' "$TMP/codes.out")"
    # Gegenseite.
    for f in frueher_NEED_MORE frueher_NEW_FORMAT; do
      if grep "^$f=" "$TMP/codes.out" | grep >/dev/null -c "unknown error code"; then
        ok "$f ist von libmpg123 als unbekannt gemeldet"
      else
        nok "$f ist von libmpg123 als unbekannt gemeldet" "$(grep "^$f=" "$TMP/codes.out")"
      fi
    done
  else
    nok "Codeprogramm uebersetzt" "$(tail -2 "$TMP/codes.log")"
  fi

  # ── Teil 2: Die Breite der FFI-Rueckgabe ───────────────────────────────────
  # MP3OpenFile auf eine nicht vorhandene Datei liefert in C -1. Ohne
  # Breitenangabe kaeme 4294967295 an.
  cat > "$TMP/breite.lyx" <<'EOF'
unit main;
import std.io;
import std.audio.mpg123;
fn main(): int64 {
  var mh: int64 := MP3Init();
  if (mh == 0) { PrintStrLn("INIT-FEHLER"c); return 1; }
  var rc: int64 := MP3OpenFile(mh, "/gibtsnicht-3037.mp3"c);
  PrintStr("open="c); PrintInt(rc); PrintStr("\n"c);
  if (rc == MPG123_ERROR) { PrintStrLn("vergleich=trifft"c); }
  else { PrintStrLn("vergleich=trifft-nicht"c); }
  MP3Close(mh);
  return 0;
}
EOF
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/breite.lyx" -o "$TMP/breite" >"$TMP/breite.log" 2>&1); then
    (ulimit -v 4000000; "$TMP/breite") > "$TMP/breite.out" 2>"$TMP/breite.err"
    grep -q "^open=-1$" "$TMP/breite.out" \
      && ok "MP3OpenFile meldet -1, nicht 4294967295" \
      || nok "MP3OpenFile meldet -1" "$(grep '^open=' "$TMP/breite.out")"
    grep -q "^vergleich=trifft$" "$TMP/breite.out" \
      && ok "der Vergleich gegen MPG123_ERROR trifft" \
      || nok "der Vergleich gegen MPG123_ERROR trifft" "$(grep '^vergleich=' "$TMP/breite.out")"
  else
    nok "Breitenprogramm uebersetzt" "$(tail -2 "$TMP/breite.log")"
  fi
fi

# ── Teil 3: MP3Parse an einer echten Datei ───────────────────────────────────
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  echo "SKIP ffmpeg/ffprobe nicht vorhanden -- Teil 3 entfaellt"
else
  # Zwei Dateien: eine mit winzigem Tag (34 Byte) und eine mit einem Tag ueber
  # 128 Byte. Erst ab 128 je Byte gehen synchsafe und gewoehnlich big-endian
  # auseinander -- eine Datei mit kleinem Tag haette den Lesefehler NICHT
  # gezeigt und waere als Nachweis wertlos gewesen.
  ffmpeg -v error -f lavfi -i "sine=frequency=440:duration=1" -ar 44100 -ac 1 \
      -y "$TMP/klein.mp3" 2>/dev/null
  ffmpeg -v error -f lavfi -i "sine=frequency=440:duration=1" -ar 44100 -ac 2 \
      -metadata title="$(printf 'T%.0s' $(seq 1 200))" \
      -metadata artist="$(printf 'A%.0s' $(seq 1 200))" \
      -y "$TMP/gross.mp3" 2>/dev/null

  # Der Pfad wird eingesetzt statt uebergeben -- std.audio bringt keine
  # Argumentbehandlung mit, und ein eigener argv-Weg waere hier nur eine
  # weitere Fehlerquelle im Messmittel.
  cat > "$TMP/parse.lyx.vorlage" <<'EOF'
unit main;
import std.io;
import std.audio;
fn main(): int64 {
  var pfad: pchar := "@@PFAD@@"c;
  var info: AudioInfo;
  var rc: int64 := MP3Parse(pfad, info);
  PrintStr("rc="c); PrintInt(rc); PrintStr("\n"c);
  PrintStr("offset="c); PrintInt(info.dataOffset); PrintStr("\n"c);
  PrintStr("rate="c); PrintInt(info.sampleRate); PrintStr("\n"c);
  PrintStr("kanaele="c); PrintInt(info.channels); PrintStr("\n"c);
  return 0;
}
EOF
  baue() {   # $1 Datei -> uebersetzt $TMP/parse
    sed "s|@@PFAD@@|$1|" "$TMP/parse.lyx.vorlage" > "$TMP/parse.lyx"
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/parse.lyx" -o "$TMP/parse" >"$TMP/parse.log" 2>&1)
  }
  if baue "$TMP/klein.mp3"; then
    pruefe() {   # $1 Datei  $2 erwartete Kanalzahl
      local datei="$1" kan="$2" name
      name="$(basename "$datei")"
      baue "$datei" || { nok "$name: Programm uebersetzt" "$(tail -2 "$TMP/parse.log")"; return; }
      (ulimit -v 4000000; "$TMP/parse") > "$TMP/p.out" 2>"$TMP/p.err"

      # Der ID3-Tag ist zehn Byte Kopf plus die synchsafe Groesse aus 6..9.
      local b6 b7 b8 b9 soll
      b6=$(od -An -tu1 -j6 -N1 "$datei" | tr -d ' ')
      b7=$(od -An -tu1 -j7 -N1 "$datei" | tr -d ' ')
      b8=$(od -An -tu1 -j8 -N1 "$datei" | tr -d ' ')
      b9=$(od -An -tu1 -j9 -N1 "$datei" | tr -d ' ')
      soll=$(( 10 + (((b6 & 127) << 21) | ((b7 & 127) << 14) | ((b8 & 127) << 7) | (b9 & 127)) ))

      grep -q "^rc=0$" "$TMP/p.out" \
        && ok "$name wird gelesen (rc 0)" \
        || nok "$name wird gelesen" "$(grep '^rc=' "$TMP/p.out")"
      grep -q "^offset=$soll$" "$TMP/p.out" \
        && ok "$name: dataOffset $soll (ID3-Groesse aus Byte 6..9, synchsafe)" \
        || nok "$name: dataOffset $soll" "$(grep '^offset=' "$TMP/p.out")"

      # Die Kennwerte nennt ffprobe unabhaengig.
      local sr
      sr=$(ffprobe -v error -show_entries stream=sample_rate -of default=nw=1:nk=1 "$datei")
      grep -q "^rate=$sr$" "$TMP/p.out" \
        && ok "$name: Abtastrate $sr wie von ffprobe genannt" \
        || nok "$name: Abtastrate $sr" "$(grep '^rate=' "$TMP/p.out")"
      grep -q "^kanaele=$kan$" "$TMP/p.out" \
        && ok "$name: $kan Kanal/Kanaele" \
        || nok "$name: $kan Kanal/Kanaele" "$(grep '^kanaele=' "$TMP/p.out")"

      # Keine Debug-Ausgabe. Eine Bibliotheksfunktion schreibt nicht auf stdout:
      # bei einem Programm, das PCM nach stdout gibt, laegen die Zeilen mitten
      # in den Audiodaten.
      if grep -qE "^(ID3:|Searching from|First bytes)" "$TMP/p.out"; then
        nok "$name: keine Debug-Ausgabe von MP3Parse" "$(grep -E '^(ID3:|Searching|First)' "$TMP/p.out" | head -1)"
      else
        ok "$name: keine Debug-Ausgabe von MP3Parse"
      fi
    }
    pruefe "$TMP/klein.mp3" 1
    pruefe "$TMP/gross.mp3" 2

    # Gegenseite: Muell wird abgewiesen, nicht als Erfolg mit Rate 0 gemeldet.
    head -c 4096 /dev/urandom > "$TMP/muell.mp3"
    baue "$TMP/muell.mp3"
    (ulimit -v 4000000; "$TMP/parse") > "$TMP/m.out" 2>&1
    if grep -q "^rc=0$" "$TMP/m.out" && grep -q "^rate=0$" "$TMP/m.out"; then
      nok "Muelldatei wird abgewiesen" "rc 0 bei Abtastrate 0"
    else
      ok "Muelldatei wird abgewiesen oder mit gueltiger Rate gelesen"
    fi
  else
    nok "Parse-Programm uebersetzt" "$(tail -2 "$TMP/parse.log")"
  fi
fi

# ── Teil 4: die Dauer je Layer und Bitratenart (#3118) ───────────────────────
# Gemessen gegen ffprobe, nicht gegen die eigene Rechnung.
if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
  ton() { ffmpeg -v error -f lavfi -i "sine=frequency=440:duration=$1" "${@:3}" -y "$TMP/$2" 2>/dev/null; }
  ton 1 l2.mp3  -ar 44100 -ac 1 -c:a mp2 -b:a 192k -f mp2
  ton 3 cbr.mp3 -ar 44100 -ac 2 -c:a libmp3lame -b:a 128k
  ton 3 vbr.mp3 -ar 44100 -ac 1 -c:a libmp3lame -q:a 2
  ton 3 m2.mp3  -ar 22050 -ac 1 -c:a libmp3lame -q:a 4
  cat > "$TMP/dauer.vorlage" <<'EOF'
unit main;
import std.io;
import std.audio;
fn main(): int64 {
  var info: AudioInfo;
  var rc: int64 := MP3Parse("@@PFAD@@"c, info);
  PrintInt(info.durationMs); PrintStr("\n"c);
  return rc;
}
EOF
  for n in l2 cbr vbr m2; do
    [ -s "$TMP/$n.mp3" ] || { echo "SKIP $n.mp3: ffmpeg hat keinen Kodierer"; continue; }
    sed "s|@@PFAD@@|$TMP/$n.mp3|" "$TMP/dauer.vorlage" > "$TMP/dauer.lyx"
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/dauer.lyx" -o "$TMP/dauer" >"$TMP/dauer.log" 2>&1) \
      || { nok "$n: Dauerprogramm uebersetzt" "$(tail -2 "$TMP/dauer.log")"; continue; }
    ist=$(ulimit -v 4000000; "$TMP/dauer")
    soll=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$TMP/$n.mp3" | awk '{printf "%d", $1*1000}')
    if [ "$ist" -ge $((soll - 100)) ] && [ "$ist" -le $((soll + 100)) ]; then ok "$n: Dauer $ist ms (ffprobe $soll)"
    else nok "$n: Dauer wie ffprobe" "gemessen $ist, ffprobe $soll"; fi
  done
fi

echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
