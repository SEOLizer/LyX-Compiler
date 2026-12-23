#!/usr/bin/env bash
# #3008, #3006, #3009 -- Nebenlaeufigkeit von std.alloc und std.thread.
#
# #3008: alloc()/free() waren nicht nebenlaeufigkeitssicher. Gemessen mit vier
#        Threads und je 300 Anforderungen: rund 1100 von 1200 Zeigern DOPPELT
#        vergeben. Hier wird deshalb nicht "laeuft durch" geprueft, sondern die
#        Zahl der Dubletten UND der Inhalt der Bloecke (jeder Thread schreibt
#        seine Nummer ueber die ganzen 64 Byte und liest sie zurueck).
# #3006: ThreadJoin gab den TID-Slot frei, ThreadIsRunning las weiter dorthin
#        und meldete 1 fuer einen beendeten Thread, sobald die naechste
#        Allokation denselben Block bekam. Der Test stellt genau das her: ein
#        MutexNew() auf derselben Adresse, dann MutexLock.
# #3009: feste Deckel. Die TLS-Tabelle trug 64 Slots und gab sie beim
#        Threadende nie zurueck -- ab dem 65. seriell erzeugten Thread sah
#        keiner mehr seinen eigenen Wert. Und unter dem Threadstack lag keine
#        Waechterseite; ein Ueberlauf traf, je nach Platzierung, die
#        Nachbarabbildung.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

uebersetze() {   # $1 = Quelle, $2 = Ziel
  if ! "$LYXC" --std-path=. "$1" -o "$2" > "$2.log" 2>&1; then
    nok "uebersetzt nicht: $(basename "$1") -- $(grep -iE 'error' "$2.log" | head -1)"
    return 1
  fi
  return 0
}

# ───────────────────────────── #3008: Dubletten und Inhalt
cat > "$TMP/dub.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;

con NT: int64 := 4;
con NM: int64 := 300;

var ergBlock: int64 := 0;   // Zeiger je Anforderung
var inhBlock: int64 := 0;   // zurueckgelesene Threadnummer je Anforderung
var startTor: int64 := 0;

fn arbeiter(idx: int64): int64 {
  var basis: int64 := ergBlock + idx * NM * 8;
  var ibas:  int64 := inhBlock + idx * NM * 8;
  while (atomic_load(startTor) == 0) { }
  var i: int64 := 0;
  while (i < NM) {
    var p: int64 := alloc(64);
    poke64(basis + i * 8, p);
    if (p != 0) {
      // ganze 64 Byte mit der eigenen Nummer fuellen ...
      var j: int64 := 0;
      while (j < 64) { poke64(p + j, idx + 1); j := j + 8; }
      // ... und zurueckstellen, damit ein fremder Schreiber auffaellt
      poke64(ibas + i * 8, peek64(p + 56));
    }
    i := i + 1;
  }
  return 0;
}

fn main(): int64 {
  ergBlock := mmap(0, NT * NM * 8, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  inhBlock := mmap(0, NT * NM * 8, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  startTor := mmap(0, 4096, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  poke64(startTor, 0);
  var th: int64 := mmap(0, NT * 32, MMAP_PROT_RW, MMAP_ANON, -1, 0);

  // Beide Seiten der Anmeldung messen: vor dem ersten Thread schlossfrei.
  PrintLn("vorThreads=" + IntToStr(AllocNebenlaeufigZahl()));

  var k: int64 := 0;
  while (k < NT) {
    var t: Thread := ThreadCreate(arbeiter as int64, k);
    poke64(th + k * 32, t.handle);
    poke64(th + k * 32 + 8, t.tid);
    poke64(th + k * 32 + 16, t.stack);
    poke64(th + k * 32 + 24, t.stackBytes);
    k := k + 1;
  }
  PrintLn("nachThreads=" + IntToStr(AllocNebenlaeufigZahl()));
  var los: int64 := atomic_store(startTor, 1);
  k := 0;
  while (k < NT) {
    var tj: Thread;
    tj.handle := peek64(th + k * 32);
    tj.tid    := peek64(th + k * 32 + 8);
    tj.stack  := peek64(th + k * 32 + 16);
    tj.stackBytes := peek64(th + k * 32 + 24);
    ThreadJoin(tj);
    k := k + 1;
  }

  var n: int64 := NT * NM;
  var dub: int64 := 0;
  var nullp: int64 := 0;
  var fremd: int64 := 0;
  var i: int64 := 0;
  while (i < n) {
    var pi: int64 := peek64(ergBlock + i * 8);
    if (pi == 0) { nullp := nullp + 1; }
    var soll: int64 := (i / NM) + 1;
    if (pi != 0 && peek64(inhBlock + i * 8) != soll) { fremd := fremd + 1; }
    var j: int64 := i + 1;
    while (j < n) {
      if (pi != 0 && pi == peek64(ergBlock + j * 8)) { dub := dub + 1; }
      j := j + 1;
    }
    i := i + 1;
  }
  PrintLn("zeiger=" + IntToStr(n) + " dubletten=" + IntToStr(dub) + " null=" + IntToStr(nullp) + " fremdinhalt=" + IntToStr(fremd));
  return 0;
}
EOF

if uebersetze "$TMP/dub.lyx" "$TMP/dub"; then
  AUS="$("$TMP/dub" 2>&1)"
  Z="$(printf '%s\n' "$AUS" | grep '^zeiger=')"
  if [ "$Z" = "zeiger=1200 dubletten=0 null=0 fremdinhalt=0" ]; then
    ok "#3008: 4 Threads x 300 alloc -- keine Dublette, kein fremder Inhalt"
  else
    nok "#3008: '$Z' erwartet 'zeiger=1200 dubletten=0 null=0 fremdinhalt=0'"
  fi
  if printf '%s\n' "$AUS" | grep -q '^vorThreads=0$'; then
    ok "#3008: vor dem ersten Thread laeuft der Pool schlossfrei"
  else
    nok "#3008: Pool meldet schon vor dem ersten Thread Nebenlaeufigkeit: $(printf '%s\n' "$AUS" | grep '^vorThreads=')"
  fi
  if printf '%s\n' "$AUS" | grep -qE '^nachThreads=[1-9]'; then
    ok "#3008: nach ThreadCreate ist der gesperrte Betrieb an"
  else
    nok "#3008: ThreadCreate meldet den Allokator nicht an: $(printf '%s\n' "$AUS" | grep '^nachThreads=')"
  fi
fi

# ───────────────────────────── #3009: TLS ueber 64 Threads hinaus
cat > "$TMP/tls.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;

var k1: int64 := 0;
var erg: int64 := 0;

fn arb(idx: int64): int64 {
  var rc: int64 := TLSSetValue(k1, 1000 + idx);
  poke64(erg + idx * 24, 1000 + idx);
  poke64(erg + idx * 24 + 8, TLSGetValue(k1));
  poke64(erg + idx * 24 + 16, rc);
  return 0;
}

fn main(): int64 {
  k1 := TLSKeyCreate();
  erg := mmap(0, 100 * 24, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  var i: int64 := 0;
  while (i < 100) {
    var t: Thread := ThreadCreate(arb as int64, i);
    if (t.handle == 0) { PrintLn("createFehler=" + IntToStr(i)); }
    ThreadJoin(t);
    i := i + 1;
  }
  var falsch: int64 := 0;
  var rcFehler: int64 := 0;
  i := 0;
  while (i < 100) {
    if (peek64(erg + i * 24 + 8) != peek64(erg + i * 24)) { falsch := falsch + 1; }
    if (peek64(erg + i * 24 + 16) != 0) { rcFehler := rcFehler + 1; }
    i := i + 1;
  }
  PrintLn("tls100 falsch=" + IntToStr(falsch) + " setRcFehler=" + IntToStr(rcFehler));
  // Wiederverwendung: nach 100 seriellen Threads darf die Tabelle klein
  // geblieben sein -- der Slot wird beim Join zurueckgegeben.
  PrintLn("slots=" + IntToStr(TLSSlotZahl()));
  // ungesetzt vs. abgelegtes 0
  var k2: int64 := TLSKeyCreate();
  PrintLn("hatWertVorher=" + IntToStr(TLSHatWert(k2)) + " wert=" + IntToStr(TLSGetValue(k2)));
  var rc2: int64 := TLSSetValue(k2, 0);
  PrintLn("hatWertNachher=" + IntToStr(TLSHatWert(k2)) + " wert=" + IntToStr(TLSGetValue(k2)));
  return 0;
}
EOF

if uebersetze "$TMP/tls.lyx" "$TMP/tls"; then
  AUS="$("$TMP/tls" 2>&1)"
  if printf '%s\n' "$AUS" | grep -q '^tls100 falsch=0 setRcFehler=0$'; then
    ok "#3009: 100 seriell erzeugte Threads sehen jeder den eigenen TLS-Wert"
  else
    nok "#3009: $(printf '%s\n' "$AUS" | grep '^tls100') -- erwartet 'falsch=0 setRcFehler=0'"
  fi
  if printf '%s\n' "$AUS" | grep -q '^slots=64$'; then
    ok "#3009: Slots werden beim Join zurueckgegeben (64 reichen fuer 100 Threads)"
  else
    nok "#3009: $(printf '%s\n' "$AUS" | grep '^slots=') -- erwartet 'slots=64', sonst wird nicht freigegeben"
  fi
  if printf '%s\n' "$AUS" | grep -q '^hatWertVorher=0 wert=0$' && printf '%s\n' "$AUS" | grep -q '^hatWertNachher=1 wert=0$'; then
    ok "#3009: TLSHatWert trennt 'nie gesetzt' von 'auf 0 gesetzt'"
  else
    nok "#3009: TLSHatWert: $(printf '%s\n' "$AUS" | grep '^hatWert' | tr '\n' ' ')"
  fi
fi

# ───────────────────────────── #3006: IsRunning nach Join
cat > "$TMP/run.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;
// Der Faden wartet, bis der Hauptfaden ihn freigibt. Ohne diese Schranke war
// die Messung "laeuft vor dem Join" zeitabhaengig: unter Last war der Faden
// fertig, bevor der Hauptfaden ThreadIsRunning erreichte, und der Test wurde
// sporadisch rot, ohne dass am Pruefling etwas falsch war.
fn wartet(tor: int64): int64 {
  while (peek64(tor) == 0) { cpu_pause(); }
  return 0;
}
fn main(): int64 {
  var tor: int64 := alloc(8);
  poke64(tor, 0);
  var t: Thread := ThreadCreate(wartet as int64, tor);
  if (t.handle == 0) { PrintLn("keinThread"); return 1; }
  PrintLn("vorJoin=" + IntToStr(ThreadIsRunning(t)));
  poke64(tor, 1);                  // Faden darf jetzt enden
  ThreadJoin(t);
  PrintLn("nachJoin=" + IntToStr(ThreadIsRunning(t)));
  // #4010: der TID-Block ist seither 16 Byte (TID + pthread_t), MutexNew nimmt 8.
  var m: Mutex;
  m.ptr := alloc(16);
  m.owner := 0;
  poke32(m.ptr, 0);
  var gleich: int64 := 0;
  if (m.ptr == t.handle) { gleich := 1; }
  MutexLock(m);
  PrintLn("gleicheAdresse=" + IntToStr(gleich) + " nachMutexLock=" + IntToStr(ThreadIsRunning(t)));
  var tor2: int64 := alloc(8);
  poke64(tor2, 0);
  var t2: Thread := ThreadCreate(wartet as int64, tor2);
  PrintLn("nachZweitemThread=" + IntToStr(ThreadIsRunning(t)) + " zweiterLaeuftOderNicht=" + IntToStr(ThreadIsRunning(t2)));
  poke64(tor2, 1);
  ThreadJoin(t2);
  return 0;
}
EOF

if uebersetze "$TMP/run.lyx" "$TMP/run"; then
  AUS="$("$TMP/run" 2>&1)"
  if printf '%s\n' "$AUS" | grep -q '^nachJoin=0$'; then
    ok "#3006: ThreadIsRunning meldet nach dem Join 0"
  else
    nok "#3006: $(printf '%s\n' "$AUS" | grep '^nachJoin=')"
  fi
  if printf '%s\n' "$AUS" | grep -q 'nachMutexLock=0$'; then
    ok "#3006: ein Mutex auf derselben Adresse wird nicht als laufender Thread gelesen"
  else
    nok "#3006: $(printf '%s\n' "$AUS" | grep 'nachMutexLock=') -- der Mutexzustand wurde als TID gelesen"
  fi
  if printf '%s\n' "$AUS" | grep -q '^gleicheAdresse=1'; then
    ok "#3006: der Versuchsaufbau trifft den Fall (Mutex bekommt genau den freigegebenen Slot)"
  else
    nok "#3006: der Mutex bekam eine andere Adresse -- der Test prueft dann nichts (Aufbau anpassen)"
  fi
  if printf '%s\n' "$AUS" | grep -q '^nachZweitemThread=0'; then
    ok "#3006: ein neuer Thread auf demselben Slot faelscht die Antwort nicht"
  else
    nok "#3006: $(printf '%s\n' "$AUS" | grep '^nachZweitemThread=')"
  fi
  if printf '%s\n' "$AUS" | grep -q '^vorJoin=1'; then
    ok "#3006: Gegenprobe -- vor dem Join meldet dieselbe Funktion 1"
  else
    nok "#3006: vor dem Join wurde nicht 1 gemeldet: $(printf '%s\n' "$AUS" | grep '^vorJoin=')"
  fi
fi

# ───────────────────────────── #3009: Waechterseite unter dem Stack
cat > "$TMP/wach.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;
fn dreh(a: int64): int64 { var i: int64 := 0; while (i < 300000000) { i := i + 1; } return 0; }
fn main(): int64 {
  var t: Thread := ThreadCreateMitStack(dreh as int64, 0, 65536);
  if (t.handle == 0) { PrintLn("keinThread"); return 1; }
  PrintLn("stackBytes=" + IntToStr(t.stackBytes));
  var ok: int64 := peek64(t.stack + 4096);
  PrintLn("nutzseiteLesbar=1 wert=" + IntToStr(ok));
  var bum: int64 := peek64(t.stack);
  PrintLn("FEHLER-waechterLesbar=" + IntToStr(bum));
  ThreadJoin(t);
  return 0;
}
EOF

if uebersetze "$TMP/wach.lyx" "$TMP/wach"; then
  AUS="$("$TMP/wach" 2>&1)"
  RC=$?
  AUS="$("$TMP/wach" 2>/dev/null)"; RC=$?
  if [ "$RC" -eq 139 ]; then
    ok "#3009: der Zugriff auf die Waechterseite scheitert laut (SIGSEGV, rc 139)"
  else
    nok "#3009: Zugriff auf die Waechterseite lieferte rc=$RC -- PROT_NONE fehlt"
  fi
  if printf '%s\n' "$AUS" | grep -q '^nutzseiteLesbar=1'; then
    ok "#3009: Gegenprobe -- die Seite ueber dem Waechter ist lesbar"
  else
    nok "#3009: schon die erste Nutzseite ist nicht lesbar -- der Stack liegt falsch"
  fi
  if printf '%s\n' "$AUS" | grep -q '^stackBytes=69632$'; then
    ok "#3009: 65536 angefordert, 69632 abgebildet (Nutzgroesse plus Waechterseite)"
  else
    nok "#3009: $(printf '%s\n' "$AUS" | grep '^stackBytes=') -- erwartet 69632"
  fi
  if printf '%s\n' "$AUS" | grep -q 'FEHLER-waechterLesbar'; then
    nok "#3009: die Waechterseite war lesbar"
  else
    ok "#3009: die Waechterseite ist nicht lesbar"
  fi
fi

# ───────────────────────────── #3009: Stackueberlauf trifft den Waechter
cat > "$TMP/ovf.lyx" <<'EOF'
import std.io;
import std.alloc;
import std.thread;
var marke: int64 := 0;
fn tief(n: int64): int64 {
  poke64(marke, n);
  if (n > 5000000) { return n; }
  return tief(n + 1);
}
fn arb(a: int64): int64 { var r: int64 := tief(0); return 0; }
fn main(): int64 {
  marke := mmap(0, 4096, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  poke64(marke, 0);
  var t: Thread := ThreadCreateMitStack(arb as int64, 0, 65536);
  if (t.handle == 0) { PrintLn("keinThread"); return 1; }
  ThreadJoin(t);
  PrintLn("tiefe=" + IntToStr(peek64(marke)));
  return 0;
}
EOF

if uebersetze "$TMP/ovf.lyx" "$TMP/ovf"; then
  "$TMP/ovf" >/dev/null 2>&1
  RC=$?
  if [ "$RC" -ge 128 ]; then
    ok "#3009: Stackueberlauf im Thread endet im Signal (rc $RC), nicht in stiller Korruption"
  else
    nok "#3009: Stackueberlauf lieferte rc=$RC -- der Ueberlauf blieb unbemerkt"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
