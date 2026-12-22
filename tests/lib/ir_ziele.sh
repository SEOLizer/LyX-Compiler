# tests/lib/ir_ziele.sh -- dasselbe Programm auf x86-64, arm64 und riscv64 (qemu)
# uebersetzen und laufen lassen; Ausgabe je Ziel in OUT_x86 / OUT_arm64 / OUT_riscv64,
# Uebersetzungsmeldung in LOG_<ziel>, Statuscodes in RC_<ziel> (Lauf) und BRC_<ziel> (Bau).
# Voraussetzung: LYXC (der Wrapper aus tests/lib/lyxc_guard.sh -- der Aufrufer bindet ihn ein), TMP, ROOT und `. tests/lib/qemu.sh` sind gesetzt (Muster:
# tests/futex_3480_test.sh). Fehlt ein Emulator, ist das ein Fehler, kein SKIP.
ziele_lauf() {   # ziele_lauf <quelle.lyx> [lyxc-Flags...]
  local src="$1"; shift
  local z b
  for z in x86 arm64 riscv64; do
    b="$TMP/$(basename "$src" .lyx).$z"
    rm -f "$b"
    if [ "$z" = x86 ]; then
      "$LYXC" "$src" -o "$b" "$@" > "$TMP/log_$z" 2>&1; eval "BRC_$z=$?"
      if [ -x "$b" ]; then timeout 20 "$b" > "$TMP/out_$z" 2> "$TMP/err_$z"; eval "RC_$z=$?"; else : > "$TMP/out_$z"; eval "RC_$z=-1"; fi
    else
      local q="$QEMU_ARM64"; [ "$z" = riscv64 ] && q="$QEMU_RISCV64"
      "$LYXC" "$src" --target="$z" -o "$b" "$@" > "$TMP/log_$z" 2>&1; eval "BRC_$z=$?"
      if [ -x "$b" ]; then timeout 20 "$q" "$b" > "$TMP/out_$z" 2> "$TMP/err_$z"; eval "RC_$z=$?"; else : > "$TMP/out_$z"; eval "RC_$z=-1"; fi
    fi
    eval "OUT_$z=\$(cat \"$TMP/out_$z\")"
  done
}
