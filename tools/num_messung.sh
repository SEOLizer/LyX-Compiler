#!/usr/bin/env bash
# tools/num_messung.sh — #3662: Laufzeit, Codegroesse, Stack, Compilerzeit und
# Wiederholungsquote der vertragstreuen num-Varianten der Referenzfunktion
# `degrees` (abs 1e-6, alle 2001 Eingaben). Bericht: docs/num-praezision.md.
#
#   tools/num_messung.sh [-r RUNDEN] [-c CPU]
#
# Reine 24 Bit und fixed 32/16, 32/18 verletzen den Vertrag und werden nicht
# gemessen. Die Varianten laufen abwechselnd (nicht blockweise), damit Last alle
# gleich trifft. Erst Korrektheit, dann Zeit.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
RUNDEN=15; CPU=3
while getopts r:c: o; do case $o in r) RUNDEN=$OPTARG;; c) CPU=$OPTARG;; *) exit 2;; esac; done
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
VARIANTEN="p53 fx19 fx21 ad"
profil() { case $1 in
  p53)  echo '@numeric(mode: precision, bits: 53)';;
  fx19) echo '@numeric(mode: fixed, width: 32, frac: 19)';;
  fx21) echo '@numeric(mode: fixed, width: 32, frac: 21)';;
  ad)   echo '@numeric(mode: adaptive, bits: 24, max_bits: 53)';; esac; }

quelle() { # <variante> <zusatzattribut>
  cat <<EOF
import std.io;
type Raw = int64 range -1000..1000;

@accuracy(abs: 0.000001, rel: 0.0)
$(profil "$1") $2
fn degrees(raw: Raw): f64 {
  var x: num := raw as num;
  var divisor: num := 10;
  return (x / divisor) as f64;
}

var ts: int64 := 0;
fn jetzt(): int64 { clock_gettime(1, ts); return peek64(ts) * 1000000000 + peek64(ts + 8); }

fn main(argc: int64, argv: pchar): int64 {
  ts := alloc(16);
  var modus: int64 := peek8(peek64(argv + 8));
  var summe: f64 := 0.0;
  if (modus == 112) {   // p: Vertrag pruefen, |r - raw/10| <= 1e-6
    var aussen: int64 := 0;
    var r: int64 := -1000;
    while (r <= 1000) {
      var d: f64 := degrees(r) - (r as f64) / 10.0;
      if (d > 0.000001 || d < -0.000001) { aussen := aussen + 1; }
      r := r + 1;
    }
    PrintStr("aussen "c); PrintInt(aussen);
    $([ "$1" = ad ] && echo 'PrintStr(" zweit "c); PrintInt(__lyx_num_zweit);')
    PrintStrLn(""c);
    return 0;
  }
  if (modus == 108) {   // l: mittlere ns je Aufruf ueber alle Eingaben
    var t0: int64 := jetzt();
    var k: int64 := 0;
    while (k < 100) {
      var r: int64 := -1000;
      while (r <= 1000) { summe := summe + degrees(r); r := r + 1; }
      k := k + 1;
    }
    var t1: int64 := jetzt();
    PrintInt((t1 - t0) * 1000 / (100 * 2001)); PrintStr(" "c); PrintInt(summe as int64); PrintStrLn(""c);
    return 0;
  }
  // w: je Eingabe kleinste Zeit aus 5 Paketen zu 500 Aufrufen, davon das Maximum.
  var schlimm: int64 := 0; var bei: int64 := 0;
  var r: int64 := -1000;
  while (r <= 1000) {
    var best: int64 := 9223372036854775807;
    var p: int64 := 0;
    while (p < 5) {
      var t0: int64 := jetzt();
      var k: int64 := 0;
      while (k < 500) { summe := summe + degrees(r); k := k + 1; }
      var t: int64 := jetzt() - t0;
      if (t < best) { best := t; }
      p := p + 1;
    }
    if (best > schlimm) { schlimm := best; bei := r; }
    r := r + 1;
  }
  PrintInt(schlimm * 1000 / 500); PrintStr(" "c); PrintInt(bei); PrintStr(" "c); PrintInt(summe as int64); PrintStrLn(""c);
  return 0;
}
EOF
}

bauen() { "$LYXC" "$1" --std-path="$ROOT" -o "$2" > "$TMP/log" 2>&1; }

for v in $VARIANTEN; do
  quelle $v "" > "$TMP/$v.lyx"
  bauen "$TMP/$v.lyx" "$TMP/$v" || { echo "Bau $v:"; grep -i error "$TMP/log"; exit 1; }
done

echo "== Vertrag (2001 Eingaben)"
for v in $VARIANTEN; do
  o=$("$TMP/$v" p); echo "$v $o"
  case "$o" in "aussen 0"*) ;; *) echo "FAIL: $v verletzt den Vertrag, keine Messung"; exit 1;; esac
done

echo "== Laufzeit, Compilerzeit (ms): $RUNDEN Runden abwechselnd auf CPU $CPU, Last $(cut -d' ' -f1 /proc/loadavg)"
for i in $(seq "$RUNDEN"); do
  for v in $VARIANTEN; do
    echo "lauf $v $(taskset -c "$CPU" "$TMP/$v" l | cut -d' ' -f1)"
    t0=$(date +%s%N); bauen "$TMP/$v.lyx" "$TMP/$v.neu"; t1=$(date +%s%N)
    echo "bau $v $(( (t1 - t0) / 1000000 ))"
  done
done > "$TMP/roh"
for i in 1 2 3; do for v in $VARIANTEN; do echo "worst $v $(taskset -c "$CPU" "$TMP/$v" w | cut -d' ' -f1,2)"; done; done >> "$TMP/roh"
python3 -I - "$TMP/roh" <<'PY'
import sys, statistics as s
d = {}; bei = {}
for z in open(sys.argv[1]):
    f = z.split(); d.setdefault((f[0], f[1]), []).append(int(f[2]))
    if f[0] == 'worst': bei.setdefault(f[1], []).append(f[3])
for k, w in [('lauf', 'ns/Aufruf'), ('bau', 'ms'), ('worst', 'ns/Aufruf')]:
    print('--', k, w, '(Median, Quartile, Min, Max)')
    for (kk, v), x in d.items():
        if kk != k: continue
        sk = 1000 if k != 'bau' else 1
        q = s.quantiles(x, n=4) if len(x) > 1 else [x[0]] * 3
        print(f'{v:5} {s.median(x)/sk:9.3f} {q[0]/sk:9.3f} {q[2]/sk:9.3f} {min(x)/sk:9.3f} {max(x)/sk:9.3f}',
              'bei raw=' + ','.join(bei.get(v, [])) if k == 'worst' else '')
PY

echo "== Befehle je Aufruf (perf stat, :u; inkl. Schleife; lastunabhaengig)"
for v in $VARIANTEN; do
  n=$(taskset -c "$CPU" perf stat -x, -e instructions:u "$TMP/$v" l 2>&1 >/dev/null | grep instructions | cut -d, -f1)
  echo "$v $(( ${n:-0} / 200100 ))"
done

echo "== Codegroesse (Datei, Byte) und kleinste @stack_limit-Schranke (Byte)"
for v in $VARIANTEN; do
  lo=16; hi=65536
  while [ $((hi - lo)) -gt 1 ]; do
    m=$(((lo + hi) / 2)); quelle $v "@stack_limit($m)" > "$TMP/s.lyx"
    if bauen "$TMP/s.lyx" "$TMP/s"; then hi=$m; else lo=$m; fi
  done
  echo "$v $(stat -c %s "$TMP/$v") $hi"
done
