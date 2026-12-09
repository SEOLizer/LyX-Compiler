#!/bin/bash
# #2873, Teil 1 (AES-Einzelblock, IDs 560..563): ir_lower senkte diese vier IDs
# auf arm64 zu IRO_PANIC, also nahm std/crypto/aes.lyx dort den Rueckfall -- und
# der ist die T-Table aus aescore.lyx. Auf x86 ist das seit #2383 nur noch der
# Rueckfall, auf ARM war es der NORMALFALL, fuer jedes Programm mit AES-GCM
# einschliesslich TLS 1.3 (#2096). Ein Tabellenzugriff haengt am Datum, die
# Zugriffsfolge ist also ueber den Cache beobachtbar: hier wird nicht nur eine
# Durchsatzluecke geschlossen, sondern ein Seitenkanal.
#
# Der Schnitt ist auf ARM anders als auf x86 -- AESE rechnet AddRoundKey ZUERST,
# AESMC ist ein eigener Befehl danach. Wer die x86-Folge 1:1 uebertraegt,
# verschluesselt mit verschobenem Rundenschluessel, und zwar still. Deshalb
# wird der WERT gegen FIPS 197 gemessen und nicht eine Invariante geprueft
# (#1829).
#
# qemu taugt, weil nur Korrektheit geprueft wird. Keine Zahl ist eine
# Zeitaussage.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
# #2048: Emulatorname EINMAL ueber den Helfer, nicht selbst gesucht
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

if [ -z "$QEMU_ARM64" ]; then echo "SKIP: qemu-aarch64 fehlt"; exit 0; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/aes.lyx" <<'LYX'
import std.crypto.aes;
import std.io;

fn hex(p: int64, n: int64) {
  var zif: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(p + i);
    PrintChar(peek8((zif as int64) + ((b >> 4) & 15)));
    PrintChar(peek8((zif as int64) + (b & 15)));
    i := i + 1;
  }
  PrintStr("\n");
}

fn main(): int64 {
  // FIPS 197, Anhang C.1: Schluessel 00..0f, Klartext 00112233445566778899aabbccddeeff
  var key: pchar  := alloc(32) as pchar;
  var pt: pchar   := alloc(16) as pchar;
  var i: int64 := 0;
  while (i < 32) { poke8((key as int64) + i, i); i := i + 1; }
  i := 0;
  while (i < 16) { poke8((pt as int64) + i, i * 17); i := i + 1; }

  var ek: pchar  := alloc(16 * 15) as pchar;
  var blk: pchar := alloc(16) as pchar;

  // ── AES-128 ───────────────────────────────────────────────────────────────
  AES128KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, peek8((pt as int64) + i)); i := i + 1; }
  aes_enc_block(blk as int64, blk as int64, ek as int64, 10);
  PrintStr("K128 "); hex(blk as int64, 16);
  var dk: pchar := alloc(16 * 15) as pchar;
  AESNIDecKeySchedule(ek, 10, dk);
  aes_dec_block(blk as int64, blk as int64, dk as int64, 10);
  PrintStr("R128 "); hex(blk as int64, 16);

  // ── AES-256 ───────────────────────────────────────────────────────────────
  // FIPS 197, Anhang C.3: Schluessel 00..1f, derselbe Klartext.
  // AES-192 fehlt in dieser Unit (keine AES192KeyExpand) -- nicht Gegenstand
  // dieses Tests, und das steht hier, damit es nicht als geprueft gilt.
  AES256KeyExpand(key, ek);
  i := 0; while (i < 16) { poke8((blk as int64) + i, peek8((pt as int64) + i)); i := i + 1; }
  aes_enc_block(blk as int64, blk as int64, ek as int64, 14);
  PrintStr("K256 "); hex(blk as int64, 16);
  AESNIDecKeySchedule(ek, 14, dk);
  aes_dec_block(blk as int64, blk as int64, dk as int64, 14);
  PrintStr("R256 "); hex(blk as int64, 16);

  // ── Bitgleichheit Hardware gegen die Softwarefassung ──────────────────────
  // Nicht nur ueber die Vektoren: 64 unterschiedliche Bloecke, Schluessel und
  // Klartext aus einem einfachen Generator. Geprueft wird der WERT, byteweise.
  AES128KeyExpand(key, ek);
  var hw: pchar := alloc(16) as pchar;
  var sw: pchar := alloc(16) as pchar;
  var ungleich: int64 := 0;
  var runde: int64 := 0;
  while (runde < 64) {
    i := 0;
    while (i < 16) {
      var v: int64 := (runde * 31 + i * 17 + 7) & 255;
      poke8((hw as int64) + i, v);
      poke8((sw as int64) + i, v);
      i := i + 1;
    }
    aes_enc_block(hw as int64, hw as int64, ek as int64, 10);
    var r: pchar := AESEncryptBlockWithKey(sw, ek, 10);
    i := 0;
    while (i < 16) {
      if (peek8((hw as int64) + i) != peek8((r as int64) + i)) { ungleich := ungleich + 1; }
      i := i + 1;
    }
    runde := runde + 1;
  }
  PrintStr("DIFF "); Print(ungleich); PrintStr("\n");
  PrintStr("HWBLOCK "); Print(AESHwBlock()); PrintStr("\n");
  return 0;
}
LYX

if ! "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=+aes "$T/aes.lyx" -o "$T/aes_a64" > "$T/l.log" 2>&1; then
  echo "FAIL: Uebersetzung mit +aes scheitert: $(grep -m1 -i error "$T/l.log")"; exit 1
fi
out=$( ( ulimit -v 4000000; timeout 120 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/aes_a64" ) 2>/dev/null )
w() { printf '%s\n' "$out" | awk -v k="$1" '$1==k{print $2}'; }

# FIPS 197 C.1 bzw. C.3 -- der WERT, nicht eine Invariante.
if [ "$(w K128)" = "69c4e0d86a7b0430d8cdb78070b4c55a" ]; then
  pr ok "AES-128 trifft FIPS 197 C.1"
else
  pr no "AES-128: $(w K128), erwartet 69c4e0d86a7b0430d8cdb78070b4c55a"
fi
if [ "$(w K256)" = "8ea2b7ca516745bfeafc49904b496089" ]; then
  pr ok "AES-256 trifft FIPS 197 C.3"
else
  pr no "AES-256: $(w K256), erwartet 8ea2b7ca516745bfeafc49904b496089"
fi
for k in R128 R256; do
  if [ "$(w $k)" = "00112233445566778899aabbccddeeff" ]; then
    pr ok "$k: Entschluesselung gibt den Klartext zurueck"
  else
    pr no "$k: $(w $k) -- der aequivalente inverse Plan passt nicht zu AESD/AESIMC"
  fi
done
if [ "$(w DIFF)" = "0" ]; then
  pr ok "64 Bloecke: Hardware bitgleich zur Softwarefassung"
else
  pr no "Hardware weicht in $(w DIFF) Bytes von der Software ab"
fi
if [ "$(w HWBLOCK)" = "1" ]; then
  pr ok "AESHwBlock() meldet auf arm64 unter -cpu max 1 (vorher immer 0)"
else
  pr no "AESHwBlock() meldet $(w HWBLOCK) -- die Emission waere unerreichbar"
fi

# ── Beide Seiten am Erzeugnis (#1823) ───────────────────────────────────────
if command -v aarch64-linux-gnu-objdump >/dev/null 2>&1; then
  dis=$(aarch64-linux-gnu-objdump -D -b binary -m aarch64 --no-show-raw-insn -z "$T/aes_a64" 2>/dev/null)
  for m in aese aesmc aesd aesimc; do
    if printf '%s' "$dis" | grep -qE "\b$m\b"; then pr ok "$m steht mit Zusage im Erzeugnis"; else pr no "$m fehlt mit Zusage"; fi
  done
  # OHNE Zusage darf kein einziger der Befehle drinstehen. Die Uebersetzung
  # gelingt trotzdem: std/crypto/aes.lyx haengt an halb der stdlib, ein
  # Abbruch haette jedes arm64-Programm mit AES unuebersetzbar gemacht. Ohne
  # Zusage steht dort derselbe laute Abbruch, den ir_lower vorher erzeugt hat.
  if "$LYXC" --std-path="$REPO" --target=arm64 "$T/aes.lyx" -o "$T/aes_nogate" > "$T/l2.log" 2>&1; then
    pr ok "ohne Zusage uebersetzt es weiter (aes.lyx haengt an halb der stdlib)"
    dis0=$(aarch64-linux-gnu-objdump -D -b binary -m aarch64 --no-show-raw-insn -z "$T/aes_nogate" 2>/dev/null)
    treffer=0
    for m in aese aesmc aesd aesimc; do
      if printf '%s' "$dis0" | grep -qE "\b$m\b"; then treffer=$((treffer+1)); fi
    done
    if [ "$treffer" -eq 0 ]; then
      pr ok "ohne Zusage steht KEINER der vier Befehle im Erzeugnis"
    else
      pr no "ohne Zusage stehen $treffer der vier Befehle drin -- SIGILL auf einer CPU ohne FEAT_AES"
    fi
    rc=0
    ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/aes_nogate" ) > /dev/null 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
      pr ok "ohne Zusage endet der Aufruf laut (rc $rc), nicht mit falschem Geheimtext"
    else
      pr no "ohne Zusage lief es durch -- womit wurde dann verschluesselt?"
    fi
  else
    pr no "ohne Zusage scheitert die Uebersetzung: $(grep -m1 -i error "$T/l2.log")"
  fi
else
  echo "SKIP(teil): aarch64-linux-gnu-objdump fehlt"
fi

# ── Die WEICHE braucht beide Antworten: Zusage UND Faehigkeit ──────────────
# Gemessener Fehler auf dem Weg hierher: AESHwBlock() fragte nur
# CpuArmHasAES(). Ohne --target-cpu=+aes sind die Befehle aber nicht emittiert,
# also waehlte die Weiche einen Weg, der im lauten Abbruch endet -- das Beispiel
# aus tests/beispiel_aes_vector_test.sh lief damit auf rc 1. Jetzt muss der
# allgemeine Weg ohne Zusage SOFTWARE waehlen und durchlaufen.
cat > "$T/weiche.lyx" <<'LYX'
import std.crypto.aes;
import std.io;
fn main(): int64 {
  var key: pchar := alloc(32) as pchar;
  var i: int64 := 0;
  while (i < 32) { poke8((key as int64) + i, i); i := i + 1; }
  var ek: pchar := alloc(16 * 15) as pchar;
  AES128KeyExpand(key, ek);
  var blk: pchar := alloc(16) as pchar;
  i := 0; while (i < 16) { poke8((blk as int64) + i, i * 17); i := i + 1; }
  var r: pchar := AESEncryptBlockWithKey(blk, ek, 10);
  var zif: pchar := "0123456789abcdef"c;
  PrintStr("W ");
  i := 0;
  while (i < 16) {
    var b: int64 := peek8((r as int64) + i);
    PrintChar(peek8((zif as int64) + ((b >> 4) & 15)));
    PrintChar(peek8((zif as int64) + (b & 15)));
    i := i + 1;
  }
  PrintStr(" HW "); Print(AESHwBlock()); PrintStr("\n");
  return 0;
}
LYX
for zusage in mit ohne; do
  if [ "$zusage" = "mit" ]; then
    "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=+aes "$T/weiche.lyx" -o "$T/w_$zusage" > "$T/lw.log" 2>&1
  else
    "$LYXC" --std-path="$REPO" --target=arm64 "$T/weiche.lyx" -o "$T/w_$zusage" > "$T/lw.log" 2>&1
  fi
  if [ ! -s "$T/w_$zusage" ]; then pr no "Weichenprogramm ($zusage Zusage) uebersetzt nicht"; continue; fi
  wrc=0
  wout=$( ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/w_$zusage" ) 2>/dev/null ) || wrc=$?
  wv=$(printf '%s\n' "$wout" | awk '$1=="W"{print $2}')
  wh=$(printf '%s\n' "$wout" | awk '$1=="W"{print $4}')
  if [ "$wrc" = "0" ] && [ "$wv" = "69c4e0d86a7b0430d8cdb78070b4c55a" ]; then
    pr ok "allgemeiner Weg ($zusage Zusage) rechnet richtig und laeuft durch"
  else
    pr no "allgemeiner Weg ($zusage Zusage): rc $wrc, Wert '$wv'"
  fi
  if [ "$zusage" = "ohne" ] && [ "$wh" != "0" ]; then
    pr no "AESHwBlock() meldet ohne Zusage $wh -- die Weiche waehlt nicht emittierte Befehle"
  fi
  if [ "$zusage" = "mit" ] && [ "$wh" != "1" ]; then
    pr no "AESHwBlock() meldet mit Zusage $wh -- der Hardwareweg bleibt ungenutzt"
  fi
done

# ── Der Panikzweig bleibt, wo es die Befehle nicht gibt ─────────────────────
if "$LYXC" --std-path="$REPO" --target=riscv64 "$T/aes.lyx" -o "$T/aes_rv" > "$T/l3.log" 2>&1; then
  pr ok "riscv64 uebersetzt weiter (der Aufruf bleibt der laute Panikzweig)"
else
  pr no "riscv64 uebersetzt die Einheit nicht mehr: $(grep -m1 -i error "$T/l3.log")"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-Einzelblock in Hardware, FIPS 197 geprueft, Gate beidseitig am Erzeugnis (#2873 Teil 1)"
