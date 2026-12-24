#!/usr/bin/env bash
# tests/ec_paritaet_3910_test.sh — #3910: EcPointDecode las die Paritaet an Byte 31,
# bei P-384 lieferte es darum oft p-y. Beide Praefixe muessen auf jeder Kurve ein
# y mit genau dieser Paritaet liefern, die vier P-384-Vektoren den richtigen Wert.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.alloc;
import std.io;
import std.crypto.ec;

fn hv(c: int64): int64 { if (c > 57) { return c - 87; } return c - 48; }
fn unhex(h: pchar, out: int64): int64 {
  var i: int64 := 0;
  while (peek8(h as int64 + i) != 0) {
    poke8(out + i / 2, hv(peek8(h as int64 + i)) * 16 + hv(peek8(h as int64 + i + 1)));
    i := i + 2;
  }
  return i / 2;
}
var fehler: int64 := 0;
fn beide(curve: int64, comp: pchar): void {
  var e: int64 := alloc(128); var n: int64 := unhex(comp, e);
  var x: int64 := alloc(64); var y: int64 := alloc(64); var a: int64 := alloc(128);
  var fb: int64 := EcFieldBytes(curve);
  var pre: int64 := 2;
  while (pre <= 3) {
    poke8(e, pre);
    if (!EcPointDecode(curve, e, n, x, y)) { fehler := fehler + 1; }
    if ((peek8(y + fb - 1) & 1) != pre - 2) { fehler := fehler + 1; }
    EcPointEncode(curve, x, y, true, a);
    if (peek8(a) != pre) { fehler := fehler + 1; }
    pre := pre + 1;
  }
}
fn wert(comp: pchar, unc: pchar): void {
  var e: int64 := alloc(128); var n: int64 := unhex(comp, e);
  var u: int64 := alloc(128); unhex(unc, u);
  var x: int64 := alloc(64); var y: int64 := alloc(64);
  if (!EcPointDecode(EC_P384, e, n, x, y)) { fehler := fehler + 1; return; }
  var i: int64 := 0;
  while (i < 48) { if (peek8(y + i) != peek8(u + 49 + i)) { fehler := fehler + 1; return; } i := i + 1; }
}
pub fn main(): int64 {
  wert("03aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7"c, "04aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab73617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5f"c);
  wert("0208d999057ba3d2d969260045c55b97f089025959a6f434d651d207d19fb96e9e4fe0e86ebe0e64f85b96a9c75295df61"c, "0408d999057ba3d2d969260045c55b97f089025959a6f434d651d207d19fb96e9e4fe0e86ebe0e64f85b96a9c75295df618e80f1fa5b1b3cedb7bfe8dffd6dba74b275d875bc6cc43e904e505f256ab4255ffd43e94d39e22d61501e700a940e80"c);
  wert("03077a41d4606ffa1464793c7e5fdc7d98cb9d3910202dcd06bea4f240d3566da6b408bbae5026580d02d7e5c70500c831"c, "04077a41d4606ffa1464793c7e5fdc7d98cb9d3910202dcd06bea4f240d3566da6b408bbae5026580d02d7e5c70500c831c995f7ca0b0c42837d0bbe9602a9fc998520b41c85115aa5f7684c0edc111eacc24abd6be4b5d298b65f28600a2f1df1"c);
  wert("03138251cd52ac9298c1c8aad977321deb97e709bd0b4ca0aca55dc8ad51dcfc9d1589a1597e3a5120e1efd631c63e1835"c, "04138251cd52ac9298c1c8aad977321deb97e709bd0b4ca0aca55dc8ad51dcfc9d1589a1597e3a5120e1efd631c63e1835cacae29869a62e1631e8a28181ab56616dc45d918abc09f3ab0e63cf792aa4dced7387be37bba569549f1c02b270ed67"c);
  beide(EC_P384, "02aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7"c);
  beide(EC_P256, "026b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296"c);
  beide(EC_SECP256K1, "0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"c);
  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\n"c);
  return fehler;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
out="$(ulimit -v 3000000; timeout 30 "$TMP/p")"; rc=$?
echo "$out"
[ "$rc" = 0 ] && [ "$out" = "fehler=0" ] || { echo "FAIL: rc=$rc"; exit 1; }
echo "PASS"
