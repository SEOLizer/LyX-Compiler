#!/usr/bin/env bash
# S2-Sammeltanz: #3101 (make-Standardziel), #3217 (time_ms/time_us),
# #3218 (ISSNFormat), #3205 (kein Test beendet fremde s_server).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# --- #3101 ---
ziel="$(cd "$ROOT" && make -pn 2>/dev/null | grep -m1 '^\.DEFAULT_GOAL')"
[ "$ziel" = ".DEFAULT_GOAL := build" ] && ok "nacktes make baut den Compiler" \
  || bad "Standardziel ist '$ziel'"

# --- #3217: die WERTE, nicht das Vorhandensein ---
cat > "$T/z.lyx" <<'LYX'
unit main;
import std.os;
import std.io;
fn main(): int64 {
  var a: int64 := time_ms();
  var u: int64 := time_us();
  var ts: int64 := alloc(16);
  poke64(ts, 0); poke64(ts + 8, 60000000);   // 60 ms
  sys_nanosleep(ts, 0);
  var dm: int64 := time_ms() - a;
  var du: int64 := time_us() - u;
  if (dm < 55 || dm > 5000) { PrintInt(dm); PrintLn(" ms"c); return 1; }
  if (du < 55000 || du > 5000000) { PrintInt(du); PrintLn(" us"c); return 2; }
  return 0;
}
LYX
# --- #3218 ---
cat > "$T/i.lyx" <<'LYX'
unit main;
import std.validate.issn;
import std.io;
fn main(): int64 {
  var a: int64 := ISSNFormat("0317 8471"c);
  if (a == 0) { return 1; }
  PrintLn(a as pchar);
  var b: int64 := ISSNFormat("2434-561x"c);
  if (b == 0) { return 2; }
  PrintLn(b as pchar);
  if (ISSNFormat("1234567"c) != 0) { return 3; }
  return 0;
}
LYX
for p in z i; do
  if ! ( cd "$T" && timeout 300 "$LYXC" --std-path="$ROOT" $p.lyx -o $p ) >"$T/$p.log" 2>&1; then
    bad "$p uebersetzt nicht: $(grep -m1 -i error "$T/$p.log")"; continue
  fi
  aus="$( ulimit -v 4000000 -c 0; timeout 30 "$T/$p" 2>&1 )"; rc=$?
  if [ $p = z ]; then
    [ $rc = 0 ] && ok "time_ms/time_us messen eine 60-ms-Pause" || bad "Zeitmessung rc=$rc: $aus"
  else
    soll="$(printf '0317-8471\n2434-561X')"
    [ $rc = 0 ] && [ "$aus" = "$soll" ] && ok "ISSNFormat in std.validate.issn" \
      || bad "ISSNFormat rc=$rc: $(echo "$aus" | tr '\n' ' ')"
  fi
done

# --- #3205: ein Portmuster in pkill trifft Server anderer Tests ---
muster="$(grep -lE '^[^#]*pkill[^#]*s_server -accept [0-9]' "$ROOT"/tests/*.sh | grep -v "/$(basename "$0")\$" || true)"
[ -z "$muster" ] && ok "kein Test beendet s_server ueber ein Portmuster" \
  || bad "Portmuster in: $muster"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "ALL PASS"
