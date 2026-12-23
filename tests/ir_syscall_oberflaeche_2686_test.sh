#!/usr/bin/env bash
# tests/ir_syscall_oberflaeche_2686_test.sh — #2686, #2687, #2681, #2683:
# die Builtin- und Syscalloberflaeche gilt auf JEDEM Ziel, nicht nur auf x86.
#
# ── Warum diese vier zusammen ─────────────────────────────────────────────
# Alle vier waren dieselbe Lage: ein Builtin ist in sema registriert oder ein
# Wrapper steht in std/, aber auf dem IR-Weg (arm64, riscv64) fehlte die
# Abbildung. Auf x86 fiel nichts auf, weil der AST-Weg dort gar nicht
# vorbeikommt.
#
#   #2686  sys_socket & Familie -> "Builtin-ID 48 wird im Linux-Zweig nicht
#          behandelt"; KEIN Netzprogramm uebersetzte fuer arm64/riscv64.
#   #2687  PrintChar            -> "unbekannter Name im Aufruf: PrintChar"
#   #2681  sys_umask           -> gab es gar nicht, auf keinem Ziel
#   #2683  SignalFd            -> ohne Flags und ohne Signalsatz
#
# Das ist nicht nur Vollstaendigkeit: lyxos teilt den IR-Weg mit arm64 und
# riscv64, und das ist der Weg, auf dem sich lyxos-Befunde OHNE Geraet
# nachmessen lassen. Solange Sockets dort nicht uebersetzten, war jeder
# gemeldete lyxos-Netzbefund nur am Geraet pruefbar (so in #2647 erlebt).
#
# ── Gemessen wird die WIRKUNG ─────────────────────────────────────────────
# Nicht "uebersetzt": ein Syscall mit falscher Nummer oder falscher
# Argumentzahl uebersetzt tadellos und tut am Geraet das Falsche. Geprueft
# wird darum, was herauskommt -- der Handschlag steht, die Maske kehrt
# zurueck, das Zeichen erscheint, der Deskriptor blockiert nicht.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; [ -n "${SPID:-}" ] && kill "$SPID" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

emulator() {   # ziel -> Name des Emulators ("" = nativ)
  case "$1" in
    x86_64)  printf '' ;;
    arm64)   printf '%s' "$QEMU_ARM64" ;;
    riscv64) printf '%s' "$QEMU_RISCV64" ;;
  esac
}
bauen() {   # ziel, quelle, ausgabe -> 0 ok
  local flag=""
  [ "$1" != "x86_64" ] && flag="--target=$1"
  ( cd "$ROOT" && timeout 900 "$LYXC" $flag --std-path="$ROOT" "$2" -o "$3" ) \
    > "$TMP/bau_$1.log" 2>&1
}

# ── #2687 PrintChar, #2681 umask, #2683 SignalFd: ein Programm ────────────
cat > "$TMP/obf.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.process_ext;
import std.signals;

fn main(): int64 {
    // #2687: Zeichenausgabe. Der Fall > 255 ist mit drin -- das Builtin
    // nimmt das untere Byte, und wer das nicht maskiert, schreibt Muell.
    PrintChar(65); PrintChar(66); PrintChar(67); PrintLn("");
    Print("hoch "); PrintChar(565); PrintLn("");

    // #2681: umask. Die Rueckgabe ist die VORHERIGE Maske -- zweimal
    // gerufen muss die zweite Rueckgabe der erste Wert sein. Ein Wrapper,
    // der nur 0 zurueckgibt, bestuende eine Pruefung auf "laeuft".
    var alt: int64 := Umask(18);
    var wieder: int64 := Umask(alt);
    Print("umask-zweite-rueckgabe "); PrintInt(wieder); PrintLn("");

    // #2683: SFD_NONBLOCK ist uebergebbar, und EIN Deskriptor nimmt einen
    // SIGNALSATZ.
    SignalMaskBlock(SIGUSR1);
    SignalMaskBlock(SIGUSR2);
    var satz: int64 := SignalBit(SIGUSR1) | SignalBit(SIGUSR2);
    var fd: int64 := SignalFdMaske(satz, SFD_NONBLOCK);
    var puf: int64 := alloc(SIGNALFD_SIGINFO_SIZE);
    var leer: int64 := SignalFdRead(fd, puf);
    Print("nonblock-leer-kehrt-zurueck ");
    if (leer < 0) { PrintInt(1); } else { PrintInt(0); }
    PrintLn("");
    sys_kill(sys_getpid(), SIGUSR2);
    SignalFdRead(fd, puf);
    Print("satz-erstes "); PrintInt(SignalFdSigno(puf)); PrintLn("");
    sys_kill(sys_getpid(), SIGUSR1);
    SignalFdRead(fd, puf);
    Print("satz-zweites "); PrintInt(SignalFdSigno(puf)); PrintLn("");
    return 0;
}
LYXEOF

cat > "$TMP/soll.txt" <<'SOLLEOF'
ABC
umask-zweite-rueckgabe 18
nonblock-leer-kehrt-zurueck 1
satz-erstes 12
satz-zweites 10
SOLLEOF

for ziel in x86_64 arm64 riscv64; do
  emu="$(emulator "$ziel")"
  if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
    echo "    SKIP $ziel: kein Emulator im Pfad (tests/lib/qemu.sh)"
    continue
  fi
  if ! bauen "$ziel" "$TMP/obf.lyx" "$TMP/obf_$ziel"; then
    no "$ziel uebersetzt" "$(grep -m1 -iE 'error|unbekannter Name|Builtin-ID' "$TMP/bau_$ziel.log")"
    continue
  fi
  if ! ( ulimit -v 8000000 -c 0; timeout 300 $emu "$TMP/obf_$ziel" \
           > "$TMP/ist_$ziel.txt" 2>&1 ); then
    no "$ziel laeuft" "$(tail -1 "$TMP/ist_$ziel.txt")"
    continue
  fi
  fehlt=""
  while IFS= read -r z; do
    grep -qxF "$z" "$TMP/ist_$ziel.txt" || fehlt="$fehlt [$z]"
  done < "$TMP/soll.txt"
  # Das hohe Zeichen gesondert: 565 & 0xFF = 0x35.
  hoch="$(grep -m1 '^hoch ' "$TMP/ist_$ziel.txt" | cut -d' ' -f2 | head -c1 | xxd -p | head -c2)"
  [ "$hoch" = "35" ] || fehlt="$fehlt [PrintChar(565)=0x$hoch statt 0x35]"
  if [ -z "$fehlt" ]; then
    ok "$ziel: PrintChar, umask und SignalFd wirken (5 Zeilen + Maskierung)"
  else
    no "$ziel: Abweichung" "$fehlt"
  fi
done

# ── #2686 die Socketfamilie: Handschlag gegen openssl s_server ────────────
# Hier kommt die ganze Familie zum Zug: socket, setsockopt, connect, sendto
# und recvfrom in einem Lauf. Ein Test, der nur `sys_socket` prueft, waere
# auch von einer Fassung erfuellt, die beim naechsten Namen abbricht -- genau
# so war der Befund entstanden.
if ! command -v openssl >/dev/null 2>&1; then
  echo "    SKIP Socketfamilie: openssl fehlt"
else
  mkdir -p "$TMP/certs"
  ( cd "$TMP/certs"
    openssl req -x509 -newkey rsa:2048 -keyout ca.key -out ca.pem -days 365 \
      -nodes -subj "/CN=IR Socket CA" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign"
    openssl req -newkey rsa:2048 -keyout key.pem -out leaf.csr -nodes \
      -subj "/CN=pruefhost.example"
    printf 'subjectAltName=DNS:pruefhost.example\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nbasicConstraints=critical,CA:FALSE\n' > ext.cnf
    openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -sha256 -days 365 \
      -extfile ext.cnf -out cert.pem
  ) > "$TMP/openssl.log" 2>&1

  cat > "$TMP/cli.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.net.socket;
import std.crypto.der;
import std.crypto.x509;
import std.net.tls13;

fn main(): int64 {
    var port: int64 := StrToInt(GetArg(1) as pchar);
    var caPfad: pchar := GetArg(2) as pchar;
    var host: pchar := "pruefhost.example"c;
    var pem: int64 := alloc(8192);
    var pn: int64 := ReadFile(caPfad, pem as pchar, 8191);
    if (pn <= 0) { PrintLn("CA-NICHT-LESBAR"); return 1; }
    var dCa: int64 := alloc(8192);
    var lCa: int64 := PemDekodiere(pem, pn, "CERTIFICATE"c as int64, 11, dCa, 4096);
    if (lCa <= 0) { PrintLn("CA-NICHT-DEKODIERBAR"); return 1; }
    var trust: int64 := alloc(16); poke64(trust, dCa); poke64(trust + 8, lCa);
    var cfg: int64 := alloc(TlsConfigGroesse());
    TlsConfigNeu(cfg, 2);
    TlsConfigTrust(cfg, trust, 1);
    TlsConfigHost(cfg, host as int64, StrLen(host));
    TlsConfigKettePruefen(cfg, 1);
    TlsConfigZeit(cfg, 1800000000);
    var conn: TCPConn := TCPConnect(0x7F000001, port);
    var c: int64 := TlsNeu(cfg);
    var puf: int64 := alloc(32768);
    var runden: int64 := 0;
    while (!TlsFertig(c) && runden < 200) {
        var rc: int64 := TlsSchritt(c);
        if (rc < 0) { Print("ABGEWIESEN "); PrintInt(rc); PrintLn(""); return 2; }
        var m: int64 := TlsAusgabe(c, puf, 32768);
        if (m > 0) { TCPConnWrite(conn, puf as pchar, m); }
        if (!TlsFertig(c)) {
            var n: int64 := TCPConnRead(conn, puf as pchar, 32768);
            if (n <= 0) { PrintLn("VERBINDUNG-WEG"); return 3; }
            TlsFuetter(c, puf, n);
        }
        runden := runden + 1;
    }
    if (!TlsFertig(c)) { PrintLn("HANDSCHLAG-UNFERTIG"); return 4; }
    Print("HANDSCHLAG-FERTIG suite "); PrintInt(TlsSuite(c)); PrintLn("");
    TlsSchliessen(c);
    var m2: int64 := TlsAusgabe(c, puf, 32768);
    if (m2 > 0) { TCPConnWrite(conn, puf as pchar, m2); }
    TCPConnClose(conn);
    return 0;
}
LYXEOF

  P=19900
  for ziel in x86_64 arm64 riscv64; do
    emu="$(emulator "$ziel")"
    if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
      echo "    SKIP $ziel (Sockets): kein Emulator"
      continue
    fi
    if ! bauen "$ziel" "$TMP/cli.lyx" "$TMP/cli_$ziel"; then
      no "$ziel: Netzprogramm uebersetzt" "$(grep -m1 -iE 'error|Builtin-ID' "$TMP/bau_$ziel.log")"
      continue
    fi
    while ss -ltn 2>/dev/null | grep >/dev/null -c ":$P "; do P=$((P+1)); done
    # stdin des Servers ueber eine FIFO offen halten: bei EOF beendet
    # `s_server` sich sofort ("DONE", 0 accepts) und man misst das Geschirr.
    rm -f "$TMP/fifo"; mkfifo "$TMP/fifo"
    openssl s_server -accept "$P" -cert "$TMP/certs/cert.pem" \
      -key "$TMP/certs/key.pem" -tls1_3 < "$TMP/fifo" \
      > "$TMP/srv_$ziel.txt" 2>&1 &
    SPID=$!
    ( printf 'pong\n'; sleep 25 ) > "$TMP/fifo" &
    i=0
    while [ "$i" -lt 60 ]; do
      ss -ltn 2>/dev/null | grep >/dev/null -c ":$P " && break
      sleep 0.1; i=$((i+1))
    done
    aus="$(timeout 120 $emu "$TMP/cli_$ziel" "$P" "$TMP/certs/ca.pem" 2>&1)"
    kill "$SPID" 2>/dev/null; SPID=""
    P=$((P+1))
    if printf '%s' "$aus" | grep >/dev/null -c 'HANDSCHLAG-FERTIG'; then
      ok "$ziel: Socketfamilie wirkt — TLS-Handschlag gegen openssl s_server"
    else
      no "$ziel: Socketfamilie" "$(printf '%s' "$aus" | tr '\n' ' ' | head -c 80)"
    fi
  done
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
