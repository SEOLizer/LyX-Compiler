#!/usr/bin/env bash
# tests/std_blockchain_abdeckung_2960_test.sh — #2960.
#
# std/blockchain.lyx (29 exportierte Funktionen) hatte keine Testreferenz. Der
# erste Lauf fand den Defekt sofort, und zwar als ABSTURZ: der erste
# BLMinePendingTransactions einer frischen Kette faultete (rc 139).
#
# Ursache war eine Bitmaske als Rest-Pruefung. `(count & (INTERVAL - 1)) != 0`
# ist nur fuer ein Intervall richtig, das eine Zweierpotenz ist;
# BL_DIFFICULTY_INTERVAL ist 10. Fuer count = 2 ergibt 2 & 9 null, die
# Abkuerzung griff also nicht, und die Schwierigkeitsanpassung las acht
# Plaetze VOR dem Blockfeld -- `peek64(0 + BL_BLK_TIMESTAMP)`, Adresse 8.
#
# Gemessen wird hier die WIRKUNG jeder Stufe: Byte fuer Byte bei der
# Serialisierung, Gleichheit und Verschiedenheit bei Hashes, und bei jeder
# Pruefung BEIDE Seiten -- eine Signaturpruefung, die nur "gueltig" bestaetigt,
# waere auch von einer Funktion erfuellt, die immer 1 liefert.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.blockchain;
import std.crypto.ecc;
import std.crypto.sha256;

fn z(n: pchar, v: int64): void { Print(n); Print("="); PrintLn(IntToStr(v)); }

fn main(): int64 {
    // Serialisierung: Big-Endian, Byte fuer Byte
    var b: int64 := alloc(16);
    BLSerializeInt32(0x01020304, b);
    z("ser32-b0"c, peek8(b) & 255);
    z("ser32-b3"c, peek8(b+3) & 255);
    BLSerializeInt64(0x0102030405060708, b);
    z("ser64-b0"c, peek8(b) & 255);
    z("ser64-b7"c, peek8(b+7) & 255);

    // Schluesselpaar und Adresse
    var priv: int64 := alloc(32);
    var pubx: int64 := alloc(32);
    var puby: int64 := alloc(32);
    var i: int64 := 0;
    while (i < 32) { poke8(priv + i, i + 1); i += 1; }
    ECCPubFromPriv(priv, pubx, puby);
    var pk: int64 := alloc(64);
    i := 0;
    while (i < 32) { poke8(pk + i, peek8(pubx + i)); i += 1; }
    i := 0;
    while (i < 32) { poke8(pk + 32 + i, peek8(puby + i)); i += 1; }
    var addr: int64 := alloc(32);
    SHA256(pk, 64, addr);

    var empf: int64 := alloc(32);
    i := 0;
    while (i < 32) { poke8(empf + i, 200 - i); i += 1; }

    // Transaktion, Hash, Signatur
    var tx: int64 := BLNewTransaction(pk, empf, 50, 1, 0);
    z("tx-nicht-null"c, 0 - (tx != 0) as int64);
    z("coinbase-nein"c, BLIsCoinbase(tx));
    var cb: int64 := BLNewCoinbaseTx(empf, 100, 1);
    z("coinbase-ja"c, BLIsCoinbase(cb));
    var h1: int64 := alloc(32);
    var h2: int64 := alloc(32);
    BLTxHash(tx, h1);
    BLTxHash(tx, h2);
    var gleich: int64 := 1;
    i := 0;
    while (i < 32) { if ((peek8(h1+i) & 255) != (peek8(h2+i) & 255)) { gleich := 0; } i += 1; }
    z("txhash-stabil"c, gleich);
    BLTxHash(cb, h2);
    var anders: int64 := 0;
    i := 0;
    while (i < 32) { if ((peek8(h1+i) & 255) != (peek8(h2+i) & 255)) { anders := 1; } i += 1; }
    z("txhash-unterscheidet"c, anders);
    z("verify-ohne-sig"c, BLVerifyTransaction(tx));
    z("sign-rc"c, BLSignTransaction(tx, priv));
    z("verify-mit-sig"c, BLVerifyTransaction(tx));
    // Nach Manipulation des Betrags darf die Signatur NICHT mehr passen
    poke64(tx + BL_TX_AMOUNT, 999);
    z("verify-manipuliert"c, BLVerifyTransaction(tx));
    poke64(tx + BL_TX_AMOUNT, 50);
    z("verify-wieder"c, BLVerifyTransaction(tx));

    // Merkle-Wurzel
    var ptrs: int64 := alloc(2 * 8);
    poke64(ptrs, tx); poke64(ptrs + 8, cb);
    var m1: int64 := alloc(32);
    var m2: int64 := alloc(32);
    BLMerkleRoot(ptrs, 2, m1);
    BLMerkleRoot(ptrs, 2, m2);
    gleich := 1; i := 0;
    while (i < 32) { if ((peek8(m1+i)&255) != (peek8(m2+i)&255)) { gleich := 0; } i += 1; }
    z("merkle-stabil"c, gleich);
    poke64(ptrs, cb); poke64(ptrs + 8, tx);
    BLMerkleRoot(ptrs, 2, m2);
    anders := 0; i := 0;
    while (i < 32) { if ((peek8(m1+i)&255) != (peek8(m2+i)&255)) { anders := 1; } i += 1; }
    z("merkle-reihenfolge"c, anders);

    // Kette: schuerfen, Guthaben, Pruefung
    var bc: int64 := BLBlockchainNew(1, 50, 4);
    z("kette-start"c, BLChainLength(bc));
    z("kette-gueltig-leer"c, BLIsValidChain(bc));
    z("saldo-start"c, BLBlockchainGetBalance(bc, empf));
    var mined: int64 := BLMinePendingTransactions(bc, empf);
    z("mine-rc"c, 0 - (mined != 0) as int64);
    z("kette-nach-mine"c, BLChainLength(bc));
    z("saldo-nach-mine"c, BLBlockchainGetBalance(bc, empf));
    z("kette-gueltig"c, BLIsValidChain(bc));
    z("nonce"c, BLBlockchainGetNonce(bc, empf));
    var blk: int64 := BLGetBlock(bc, 0);
    z("block0"c, 0 - (blk != 0) as int64);
    z("block0-index"c, peek64(blk + BL_BLK_INDEX));
    // Der GESCHUERFTE Block (Index 1) muss das Ziel erfuellen, der Genesis
    // nicht -- er wurde nie geschuerft.
    var blk1: int64 := BLGetBlock(bc, 1);
    z("block1-index"c, peek64(blk1 + BL_BLK_INDEX));
    z("ziel-erfuellt"c, BLMeetsTarget(blk1 + BL_BLK_HASH, 1));
    z("ziel-zu-hoch"c, BLMeetsTarget(blk1 + BL_BLK_HASH, 32));
    z("ziel-genesis"c, BLMeetsTarget(blk + BL_BLK_HASH, 1));
    // Manipulierte Kette muss auffallen
    poke64(blk1 + BL_BLK_NONCE, peek64(blk1 + BL_BLK_NONCE) + 1);
    z("kette-manipuliert"c, BLIsValidChain(bc));
    return 0;
}
LYX

( cd "$ROOT" && "$LYXC" "$TMP/p.lyx" --std-path=. -o "$TMP/p" ) >"$TMP/build.log" 2>&1
if [ ! -x "$TMP/p" ]; then
  no "Testprogramm uebersetzt nicht: $(grep -iE 'error' "$TMP/build.log" | head -2 | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
( ulimit -v 4000000; timeout 180 "$TMP/p" ) > "$TMP/p.out" 2>&1
RC=$?
if [ $RC -ne 0 ]; then
  no "Testprogramm endet mit rc=$RC (139 war der Zustand vor dem Fix der Schwierigkeitsanpassung): $(tail -2 "$TMP/p.out" | tr '\n' ' ')"
  echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "Kette aufbauen, schuerfen und pruefen laeuft durch (rc 0) -- vorher rc 139 beim ersten Schuerfen"
h() { awk -F= -v k="$1" '$1==k {sub(/^[^=]*=/,""); print}' "$TMP/p.out"; }
pruef() { if [ "$(h "$1")" = "$2" ]; then ok "$3"; else no "$3: '$(h "$1")', erwartet '$2'"; fi; }

# ── Serialisierung: Big-Endian, am ersten und letzten Byte gemessen ──────
pruef ser32-b0 "1" "std.blockchain BLSerializeInt32 schreibt das hoechstwertige Byte VORN (0x01020304 -> 0x01)"
pruef ser32-b3 "4" "std.blockchain BLSerializeInt32 schreibt das niederwertigste Byte hinten (0x04)"
pruef ser64-b0 "1" "std.blockchain BLSerializeInt64 ebenso, hoechstwertig vorn"
pruef ser64-b7 "8" "std.blockchain BLSerializeInt64 ebenso, niederwertig hinten"

# ── Transaktionen ────────────────────────────────────────────────────────
pruef tx-nicht-null "-1" "std.blockchain BLNewTransaction liefert eine Transaktion"
pruef coinbase-nein "0"  "std.blockchain BLIsCoinbase sagt NEIN zu einer gewoehnlichen Transaktion"
pruef coinbase-ja   "1"  "std.blockchain BLIsCoinbase sagt JA zur Coinbase -- beide Seiten gemessen"
pruef txhash-stabil        "1" "std.blockchain BLTxHash liefert fuer dieselbe Transaktion denselben Hash"
pruef txhash-unterscheidet "1" "std.blockchain BLTxHash unterscheidet zwei Transaktionen -- sonst wuerde die Zeile darueber auch eine Nullfunktion bestehen"

# ── Signatur: drei Zustaende, nicht nur der gute ─────────────────────────
pruef verify-ohne-sig    "0" "std.blockchain BLVerifyTransaction weist eine UNSIGNIERTE Transaktion ab"
pruef sign-rc            "1" "std.blockchain BLSignTransaction meldet Erfolg"
pruef verify-mit-sig     "1" "std.blockchain BLVerifyTransaction nimmt die signierte Transaktion an"
pruef verify-manipuliert "0" "std.blockchain nach Aenderung des BETRAGS passt die Signatur nicht mehr -- die Pruefung haengt wirklich am Inhalt"
pruef verify-wieder      "1" "std.blockchain mit dem alten Betrag passt sie wieder -- der Unterschied lag am Inhalt, nicht am Zustand"

# ── Merkle-Wurzel ────────────────────────────────────────────────────────
pruef merkle-stabil      "1" "std.blockchain BLMerkleRoot ist fuer dieselbe Liste stabil"
pruef merkle-reihenfolge "1" "std.blockchain BLMerkleRoot aendert sich, wenn die REIHENFOLGE wechselt -- ein Baum, der nur die Menge haschte, waere hier gleich"

# ── Kette: schuerfen, Guthaben, Gueltigkeit ──────────────────────────────
pruef kette-start        "1"  "std.blockchain eine neue Kette hat genau den Genesisblock"
pruef kette-gueltig-leer "1"  "std.blockchain BLIsValidChain nimmt die Kette aus nur dem Genesisblock an"
pruef saldo-start        "0"  "std.blockchain Guthaben vor dem ersten Block ist 0"
pruef mine-rc            "-1" "std.blockchain BLMinePendingTransactions liefert den neuen Block"
pruef kette-nach-mine    "2"  "std.blockchain die Kette ist um einen Block gewachsen"
pruef saldo-nach-mine    "50" "std.blockchain der Schuerfer hat die Belohnung von 50 -- die WIRKUNG auf das Hauptbuch, nicht nur der Rueckgabewert"
pruef kette-gueltig      "1"  "std.blockchain BLIsValidChain nimmt die geschuerfte Kette an"
pruef nonce              "0"  "std.blockchain der Zaehler des Schuerfers bleibt 0 (eine Coinbase erhoeht ihn nicht)"
pruef block0             "-1" "std.blockchain BLGetBlock liefert den Genesisblock"
pruef block0-index       "0"  "std.blockchain Genesis traegt Index 0"
pruef block1-index       "1"  "std.blockchain der geschuerfte Block traegt Index 1"
pruef ziel-erfuellt      "1"  "std.blockchain der geschuerfte Hash erfuellt das Ziel bei Schwierigkeit 1"
pruef ziel-zu-hoch       "0"  "std.blockchain derselbe Hash erfuellt Schwierigkeit 32 NICHT -- die Pruefung ist keine Konstante"
pruef ziel-genesis       "0"  "std.blockchain der Genesisblock erfuellt das Ziel nicht -- er wurde nie geschuerft"
pruef kette-manipuliert  "0"  "std.blockchain BLIsValidChain weist die Kette ab, nachdem ein NONCE im Block geaendert wurde"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
