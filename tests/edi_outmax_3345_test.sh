#!/usr/bin/env bash
# tests/edi_outmax_3345_test.sh — EdiDocappWrite und EdiDocinfrWrite halten
# outMax ein (#3345).
#
# Referenz: ein Lauf mit 4096 Byte liefert die Nachricht; ihre Laenge L und die
# Endung "CNT+2:2'" (Zaehlsegment mit zwei Dokumenten, von Hand aus dem Format
# gerechnet) sind die Sollwerte. Danach gilt auf BEIDEN Seiten:
#   outMax = L      -> Erfolg, Laenge L, Inhalt gleich der Referenz;
#   outMax = L - 1  -> -1, und KEIN Byte ab Index L-1 wird veraendert
#                      (Waechterbytes bis L+15 bleiben stehen);
#   outMax = 10     -> -1, Waechter ab Index 10 unveraendert.
# Vor dem Fix ignorierte docWriteMsg outMax und schrieb bis 8192: der
# Abbruchfall lieferte L statt -1, der Test war rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/e.lyx" <<'EOF'
import std.io;
import std.edi.payment;
fn fuelle(p: int64, n: int64, b: int64): void {
  var i: int64 := 0;
  while (i < n) { poke8(p + i, b); i += 1; }
}
fn main(): int64 {
  var dhdr: int64 := alloc(EDI_DOCAPP_HDR_SIZE);
  fuelle(dhdr, EDI_DOCAPP_HDR_SIZE, 0);
  poke64(dhdr + EDI_DOCAPP_HDR_CREDITNUM,    "LC-2026-001"c as int64);
  poke64(dhdr + EDI_DOCAPP_HDR_CREDITNUMLEN, 11);
  poke64(dhdr + EDI_DOCAPP_HDR_BENEFICIARY,  "4012345000014"c as int64);
  poke64(dhdr + EDI_DOCAPP_HDR_BENEFLEN,     13);
  poke64(dhdr + EDI_DOCAPP_HDR_BANKBIC,      "COBADEFF"c as int64);
  poke64(dhdr + EDI_DOCAPP_HDR_BANKBICLEN,   8);
  poke64(dhdr + EDI_DOCAPP_HDR_AMOUNT,       500000);
  poke64(dhdr + EDI_DOCAPP_HDR_CURRENCY,     "EUR"c as int64);
  poke64(dhdr + EDI_DOCAPP_HDR_CURLEN,       3);
  poke64(dhdr + EDI_DOCAPP_HDR_VALIDUNTIL,   "20261231"c as int64);
  var docs: int64 := alloc(2 * EDI_DOCAPP_DOC_SIZE);
  fuelle(docs, 2 * EDI_DOCAPP_DOC_SIZE, 0);
  poke64(docs + EDI_DOCAPP_DOC_CODE,    "710"c as int64);
  poke64(docs + EDI_DOCAPP_DOC_CODELEN, 3);
  poke64(docs + EDI_DOCAPP_DOC_COPIES,  3);
  poke64(docs + EDI_DOCAPP_DOC_SIZE + EDI_DOCAPP_DOC_CODE,    "720"c as int64);
  poke64(docs + EDI_DOCAPP_DOC_SIZE + EDI_DOCAPP_DOC_CODELEN, 3);
  poke64(docs + EDI_DOCAPP_DOC_SIZE + EDI_DOCAPP_DOC_COPIES,  2);

  // Referenz: grosser Puffer.
  var ref: int64 := alloc(4096);
  fuelle(ref, 4096, 0);
  var L: int64 := EdiDocappWrite(dhdr, docs, 2, ref, 4096);
  PrintLn(L);
  // Endung "CNT+2:2'" (Zaehlsegment, zwei Dokumente).
  var endOk: int64 := 0;
  if (L >= 8) {
    var t: int64 := L - 8;
    if (peek8(ref + t) == 67 && peek8(ref + t + 1) == 78 && peek8(ref + t + 2) == 84
        && peek8(ref + t + 3) == 43 && peek8(ref + t + 4) == 50 && peek8(ref + t + 5) == 58
        && peek8(ref + t + 6) == 50 && peek8(ref + t + 7) == 39) { endOk := 1; }
  }
  PrintLn(endOk);

  // Genau passender Puffer: Erfolg, gleicher Inhalt.
  var exakt: int64 := alloc(L + 16);
  fuelle(exakt, L + 16, 90);
  PrintLn(EdiDocappWrite(dhdr, docs, 2, exakt, L));
  var gleich: int64 := 1;
  var i: int64 := 0;
  while (i < L) { if (peek8(exakt + i) != peek8(ref + i)) { gleich := 0; } i += 1; }
  PrintLn(gleich);

  // Einen Byte zu klein: -1, kein Schreiben ab L-1.
  var knapp: int64 := alloc(L + 16);
  fuelle(knapp, L + 16, 90);
  PrintLn(EdiDocappWrite(dhdr, docs, 2, knapp, L - 1));
  var wach: int64 := 1;
  i := L - 1;
  while (i < L + 16) { if (peek8(knapp + i) != 90) { wach := 0; } i += 1; }
  PrintLn(wach);

  // Winziger Puffer: -1, Waechter ab 10 unveraendert.
  var klein: int64 := alloc(L + 16);
  fuelle(klein, L + 16, 90);
  PrintLn(EdiDocappWrite(dhdr, docs, 2, klein, 10));
  var wach2: int64 := 1;
  i := 10;
  while (i < L + 16) { if (peek8(klein + i) != 90) { wach2 := 0; } i += 1; }
  PrintLn(wach2);

  // Gleiches Verhalten fuer EdiDocinfrWrite.
  var knapp2: int64 := alloc(L + 16);
  fuelle(knapp2, L + 16, 90);
  PrintLn(EdiDocinfrWrite(dhdr, docs, 2, knapp2, L - 1));
  var wach3: int64 := 1;
  i := L - 1;
  while (i < L + 16) { if (peek8(knapp2 + i) != 90) { wach3 := 0; } i += 1; }
  PrintLn(wach3);
  return 0;
}
EOF

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/e.lyx" -o "$TMP/e") >"$TMP/e.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/e" > "$TMP/out" 2>&1
  zeile() { sed -n "$1p" "$TMP/out"; }
  L="$(zeile 1)"
  [ -n "$L" ] && [ "$L" -gt 0 ] 2>/dev/null && ok "Referenz: Nachricht mit $L Byte" || no "Referenz" "erhalten '$L'"
  [ "$(zeile 2)" = 1 ] && ok "Nachricht endet mit CNT+2:2'" || no "Endung CNT+2:2'" "Zeile 2 = '$(zeile 2)'"
  [ "$(zeile 3)" = "$L" ] && ok "outMax = L: Erfolg mit Laenge L" || no "outMax = L" "erhalten '$(zeile 3)'"
  [ "$(zeile 4)" = 1 ] && ok "outMax = L: Inhalt gleich der Referenz" || no "outMax = L Inhalt" "erhalten '$(zeile 4)'"
  [ "$(zeile 5)" = -1 ] && ok "outMax = L-1 (Docapp): -1" || no "outMax = L-1" "erhalten '$(zeile 5)'"
  [ "$(zeile 6)" = 1 ] && ok "outMax = L-1: kein Byte ab L-1 geschrieben" || no "Waechter L-1" "erhalten '$(zeile 6)'"
  [ "$(zeile 7)" = -1 ] && ok "outMax = 10: -1" || no "outMax = 10" "erhalten '$(zeile 7)'"
  [ "$(zeile 8)" = 1 ] && ok "outMax = 10: kein Byte ab 10 geschrieben" || no "Waechter 10" "erhalten '$(zeile 8)'"
  [ "$(zeile 9)" = -1 ] && ok "outMax = L-1 (Docinf): -1" || no "Docinf outMax = L-1" "erhalten '$(zeile 9)'"
  [ "$(zeile 10)" = 1 ] && ok "outMax = L-1 (Docinf): kein Byte ab L-1 geschrieben" || no "Docinf Waechter" "erhalten '$(zeile 10)'"
else
  no "Uebersetzung" "$(grep -i error "$TMP/e.log" | head -1)"
fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
