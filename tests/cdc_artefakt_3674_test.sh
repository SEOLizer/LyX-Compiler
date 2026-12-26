#!/usr/bin/env bash
# tests/cdc_artefakt_3674_test.sh -- #3674: Effektpruefung am fertigen Code (src/frontend/cdc_artefakt.lyx)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }

# Eingeschleuste Syscalls: Maschinencode von Hand, gelesen wie ein Erzeugnis.
cat > "$TMP/h.lyx" <<'LYX'
import src.std.alloc;
import src.std.io;
import src.frontend.cdc_artefakt;
import src.security.capabilities;

fn lauf(c: int64, n: int64, von: int64, bis: int64) {
  CdaBeginn();
  CdaAusnehmen(von, bis);
  CdaWurzel(0);
  CdaLauf(c, n);
}
fn zeig(name: pchar, v: int64) { PrintStr(name); PrintInt(v); PrintStrLn(""c); }
fn setze(c: int64, b: int64[8], n: int64) {
  var i: int64 := 0;
  while (i < n) { poke8(c + i, b[i]); i := i + 1; }
}
fn main(): int64 {
  var c: int64 := alloc(64);
  // mov eax, 101 (ptrace); syscall; ret
  var a: int64[8] := [0xB8, 101, 0, 0, 0, 0x0F, 0x05, 0xC3];
  setze(c, a, 8); lauf(c, 8, 0, 0);
  zeig("fest="c, cdaFestN); zeig("nr="c, peek64(cdaFest)); zeig("unklar="c, cdaUnklar);
  lauf(c, 8, 0, 7);
  zeig("ausgenommen="c, cdaFestN);
  // pop rax; syscall; ret -- Nummer nicht lesbar
  var u: int64[8] := [0x58, 0x0F, 0x05, 0xC3, 0, 0, 0, 0];
  setze(c, u, 4); lauf(c, 4, 0, 0);
  zeig("pop_unklar="c, cdaUnklar);
  // int 0x80
  var t: int64[8] := [0xB8, 1, 0, 0, 0, 0xCD, 0x80, 0xC3];
  setze(c, t, 8); lauf(c, 8, 0, 0);
  zeig("int80_unklar="c, cdaUnklar);
  zeig("unbekannt_alle="c, CdaErlaubt((1 << CAP_COUNT) - 1, 999));
  zeig("read_ohne="c, CdaErlaubt(0, 0));
  zeig("read_fsread="c, CdaErlaubt(1 << CAP_FS_READ, 0));
  zeig("openat_fsread="c, CdaErlaubt(1 << CAP_FS_READ, 257));
  zeig("socket_fsread="c, CdaErlaubt(1 << CAP_FS_READ, 41));
  zeig("write_ohne="c, CdaErlaubt(0, 1));
  return 0;
}
LYX
if (ulimit -v 8000000; cd "$TMP" && timeout 300 "$LYXC" h.lyx -I "$ROOT" --std-path="$ROOT" -o h > h.log 2>&1); then
  (cd "$TMP" && ulimit -v 2000000 && timeout 60 ./h > h.out 2>&1)
  for z in fest=1 nr=101 unklar=0 ausgenommen=0 pop_unklar=1 int80_unklar=1 unbekannt_alle=0 read_ohne=0 \
           read_fsread=1 openat_fsread=1 socket_fsread=0 write_ohne=1; do
    if grep -qx "$z" "$TMP/h.out"; then ok "$z"; else nok "$z: $(grep "^${z%=*}=" "$TMP/h.out")"; fi
  done
else
  nok "Harness: $(tail -3 "$TMP/h.log")"
fi

# Saubere Programme: die Pruefung laeuft und findet keine unbestimmte Stelle.
cat > "$TMP/s.lyx" <<'LYX'
@capabilities([fs.read, fs.write, fs.create, fs.delete])
import std.fs;
import std.io;
type T = class { x: int64; fn Get(): int64 { return self.x; } };
fn main(): int64 {
  var t: T := new T(); t.x := 5;
  var s: pchar := StrConcat("a"c, IntToStr(t.Get()));
  PrintStrLn(s); PrintF64(3.25); PrintStrLn(""c);
  dispose t;
  var b: int64 := alloc(3000000);
  if (WriteFile("s.tmp"c, "hallo"c, 5) < 0) { return 2; }
  AppendFile("s.tmp"c, "x"c, 1);
  if (ReadFile("s.tmp"c, b as pchar, 63) != 6) { return 3; }
  DeleteFile("s.tmp"c);
  return 0;
}
LYX
for p in strict audit; do
  if (cd "$TMP" && rm -f s && timeout 300 "$LYXC" s.lyx -I . --std-path="$ROOT" --capability-profile=$p -o s > s.log 2>&1) \
     && grep -aq "Systemaufrufstellen.*, 0 unbestimmt" "$TMP/s.log" && grep -aq "CDC-Ergebnis: PASS" "$TMP/s.log" \
     && (cd "$TMP" && ./s >/dev/null 2>&1); then ok "sauber $p"
  else nok "sauber $p: $(grep -a 'CDC\|UNPROVEN\|error\|unbestimmt' "$TMP/s.log" | head -5)"; fi
done
exit $FAIL
