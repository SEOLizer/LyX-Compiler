#!/usr/bin/env bash
# #3097 doppeltes ThreadJoin, #3132 Signaltod, #3198 LayoutSetMindest,
# #3200 Maustasten. #3050 Kurvenvorhalt (dazu tests/aero_test.sh).
. "$(dirname "$0")/lib/s1_kopf.sh"

cat > "$TMP/join.lyx" <<'L'
unit join;
import std.thread;
import std.alloc;
fn kind(arg: int64): int64 { return 0; }
fn main(): int64 {
  var a: Thread := ThreadCreate(kind, 0);
  ThreadJoin(a);
  var puffer: int64 := mmap(0, 2097152 + 4096, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  poke64(puffer + 4096, 4711);
  ThreadJoin(a);
  Print("wert="); PrintLn(IntToStr(peek64(puffer + 4096)));
  var i: int64 := 0;
  while (i < 200) { var t: Thread := ThreadCreate(kind, 0); ThreadJoin(t); i += 1; }
  PrintLn("viele=1");
  return 0;
}
L
if baue join; then
  lauf join
  soll join "wert=4711" "zweiter ThreadJoin laesst fremden Speicher stehen"
  soll join "viele=1"   "200 Threads nacheinander"
fi

cat > "$TMP/proz.lyx" <<'L'
@capabilities([process.exec, process.exit, process.fork, process.signal, fs.read])
unit proz;
import std.process;
fn main(): int64 {
  Print("falsch="); PrintLn(IntToStr(run("/bin/false")));
  return 0;
}
L
cat > "$TMP/proz2.lyx" <<'L'
unit proz2;
import std.process;
fn main(): int64 {
  Print("kill="); PrintLn(IntToStr(shell("kill -KILL $$")));
  Print("sieben="); PrintLn(IntToStr(shell("exit 7")));
  Print("falsch="); PrintLn(IntToStr(run("/bin/false")));
  return 0;
}
L
if baue proz; then
  lauf proz
  if grep -qxF "falsch=0" "$TMP/proz.out"; then nok "nicht gelaufenes Kind meldet Erfolg"
  else ok "unter Capabilities meldet run(/bin/false) keinen Erfolg"; fi
fi
if baue proz2; then
  lauf proz2
  soll proz2 "kill=137" "Signaltod: 128 + Signal"
  soll proz2 "sieben=7" "Exit-Code bleibt"
  soll proz2 "falsch=1" "/bin/false bleibt 1"
fi

cat > "$TMP/layout.lyx" <<'L'
unit layout;
import std.lyxvision.layout;
import std.lyxvision.view;
import std.lyxvision.types;
fn fall(n: pchar, mind1: int64, mind2: int64, hoehe: int64) {
  var l: TLayout := LayoutNew(ltVertikal, 0, 0, 10, hoehe);
  var a: int64 := LayoutAddAnteil(l, 1);
  var b: int64 := LayoutAddAnteil(l, 9);
  LayoutSetMindest(l, a, mind1);
  LayoutSetMindest(l, b, mind2);
  var rc: int64 := LayoutRechnen(l);
  var r: TRect := LayoutRect(l, a);
  var s: TRect := LayoutRect(l, b);
  PrintStr(n); PrintStr("="c); PrintStr(IntToStr(rc));
  if (rc == 0) {
    PrintStr(" "c); PrintStr(IntToStr(r.by - r.ay + 1));
    PrintStr(" "c); PrintStr(IntToStr(s.by - s.ay + 1));
    PrintStr(" "c); PrintStr(IntToStr(s.by));
  }
  PrintLn(""c);
}
fn drei() {
  var l: TLayout := LayoutNew(ltVertikal, 0, 0, 10, 20);
  var a: int64 := LayoutAddAnteil(l, 1);
  var b: int64 := LayoutAddAnteil(l, 1);
  var c: int64 := LayoutAddAnteil(l, 8);
  LayoutSetMindest(l, a, 6);
  LayoutSetMindest(l, b, 3);
  PrintStr("drei="c); PrintStr(IntToStr(LayoutRechnen(l)));
  var x: TRect := LayoutRect(l, a);
  var y: TRect := LayoutRect(l, b);
  var z: TRect := LayoutRect(l, c);
  PrintStr(" "c); PrintStr(IntToStr(x.by - x.ay + 1));
  PrintStr(" "c); PrintStr(IntToStr(y.by - y.ay + 1));
  PrintStr(" "c); PrintLn(IntToStr(z.by - z.ay + 1));
}
fn main(): int64 {
  fall("ohne"c, 0, 0, 10);
  fall("m2"c, 2, 0, 10);
  fall("m4"c, 4, 0, 10);
  fall("m8"c, 8, 0, 10);
  fall("eng"c, 8, 5, 10);
  drei();
  return 0;
}
L
if baue layout; then
  lauf layout
  soll layout "ohne=0 1 9 9" "ohne Mindestmass"
  soll layout "m2=0 2 8 9"   "Mindest 2 nimmt dem anderen weg"
  soll layout "m4=0 4 6 9"   "Mindest 4"
  soll layout "m8=0 8 2 9"   "Mindest 8"
  soll layout "eng=-2"       "zwei Mindestmasse ueber der Flaeche"
  soll layout "drei=0 6 3 11" "drei Bereiche: Rest nach Gewicht"
fi

cat > "$TMP/maus.lyx" <<'L'
unit maus;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.view;
import std.lyxvision.button;
fn druck(n: pchar, b: TButton, taste: int64) {
  PrintStr(n); PrintStr("="c);
  if (b.HandleMouse(evMouseDown, taste, 1, 1) == 77) { PrintLn("ausgeloest"c); }
  else { PrintLn("nichts"c); }
}
fn main(): int64 {
  var b: TButton := ButtonCreate(0, 0, 10, 2, "OK"c, 77);
  druck("links"c, b, mbLeftButton);
  druck("rechts"c, b, mbRightButton);
  druck("mitte"c, b, mbMiddleButton);
  return 0;
}
L
if baue maus; then
  lauf maus
  soll maus "links=ausgeloest" "linke Taste drueckt den Knopf"
  soll maus "rechts=nichts"    "rechte Taste nicht"
  soll maus "mitte=nichts"     "mittlere Taste nicht"
fi

cat > "$TMP/wind.lyx" <<'L'
unit wind;
import std.aero.perf;
import std.math;
fn w(n: pchar, v: bool) { PrintStr(n); if (v) { PrintLn("=1"c); } else { PrintLn("=0"c); } }
fn main(): int64 {
  var v40: f64 := AvKurvenvorhaltNm(440.0, 25.0, 40.0);
  w("vierzig"c, v40 > 2.19 && v40 < 2.21);
  w("null"c, AvKurvenvorhaltNm(440.0, 25.0, 0.0) == 0.0);
  var steigt: bool := true;
  var vor: f64 := 0.0;
  var g: int64 := 1;
  var r: f64 := AvKurvenradiusNm(440.0, 25.0);
  var gedeckelt: bool := true;
  while (g < 180) {
    var x: f64 := AvKurvenvorhaltNm(440.0, 25.0, g as f64);
    if (AvIsError(x) == false) {
      if (x <= vor) { steigt := false; }
      if (x > r * 5.0) { gedeckelt := false; }
      vor := x;
    }
    g += 1;
  }
  w("monoton"c, steigt);
  w("deckel"c, gedeckelt);
  var tan5: f64 := 0.087488663525924;
  var k: f64 := AvKurvenvorhaltNm(440.0, 25.0, 10.0);
  w("tangens"c, AbsF64(k - r * tan5) < 0.0001);
  w("zu_weit"c, AvIsError(AvKurvenvorhaltNm(440.0, 25.0, 179.0)));
  return 0;
}
L
if baue wind; then
  lauf wind
  for n in vierzig null monoton deckel tangens zu_weit; do soll wind "$n=1" "Windvorhalt: $n"; done
fi
ende
