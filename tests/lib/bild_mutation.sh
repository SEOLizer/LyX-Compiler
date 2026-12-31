# Gemeinsam fuer die Dekoder-Tests #4142-#4145. Erwartet ROOT, LYXC, TMP.
. "$ROOT/tests/lib/lyxc_guard.sh"
FEHL=0
bild_bau() { # unit dekoder [weitere Aufrufe]
  sed "s/@F@/$1/g; s/@D@/$2/g; s|@E@|${3:-}|g" "$ROOT/tests/lib/bild_mutation.lyx.in" > "$TMP/$1.lyx"
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" ) > "$TMP/bau.log" 2>&1 \
    || { echo "FAIL Uebersetzung $1"; tail -20 "$TMP/bau.log"; exit 1; }
}
bild_lauf() { ( ulimit -v 4000000; ulimit -c 0; timeout "${BILD_FRIST:-60}" "$@" ) 2>&1; }
bild_erwarte() { # name unit datei erwartet
  local ist rc; ist="$(bild_lauf "$TMP/$2" "$3" 0)"; rc=$?
  if [ "$rc" = 0 ] && [ "$ist" = "$4" ]; then echo "PASS $1"
  else echo "FAIL $1: erwartet '$4', ist rc=$rc '$ist'"; FEHL=1; fi
}
bild_erwarte_extra() { # name unit datei erwartet
  local ist rc; ist="$(bild_lauf "$TMP/$2" "$3" 2)"; rc=$?
  if [ "$rc" = 0 ] && [ "$ist" = "$4" ]; then echo "PASS $1"
  else echo "FAIL $1: erwartet '$4', ist rc=$rc '$ist'"; FEHL=1; fi
}
bild_mutiere() { # name unit datei
  local rc; BILD_FRIST=600 bild_lauf "$TMP/$2" "$3" 1 0 > "$TMP/mut.log"; rc=$?
  if [ "$rc" = 0 ] && tail -1 "$TMP/mut.log" | grep -q '^DONE '; then
    echo "PASS Mutation $1 ($(tail -1 "$TMP/mut.log"))"
  else
    echo "FAIL Mutation $1: rc=$rc bei Fall $(tail -1 "$TMP/mut.log") (Byte = Fall/16)"; FEHL=1
  fi
}
