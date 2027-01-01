#!/usr/bin/env bash
# tests/alsa_cint_3900_test.sh — #3900: die C-`int`-Rueckgaben von libasound waren
# als int64 deklariert, -22 kam als 4294967274 an und galt als Erfolg.
# Eine nachgebaute libasound.so.2 (nur per LD_LIBRARY_PATH) macht den Fehler ohne
# Soundkarte und fuer JEDE Stufe einzeln erzeugbar.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat > "$TMP/fake.c" <<'CEOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int rc(const char *f) { const char *w = getenv("FAKE_FAIL"); return w && !strcmp(w, f) ? -22 : 1; }
int snd_pcm_open(void **h, const char *d, int s, int m) {
  *h = (void *)1;
  if (getenv("FAKE_NAME")) { fprintf(stderr, "[%s]\n", d); return strcmp(d, "weg") ? 0 : -19; }
  return 0;
}
int snd_pcm_close(void *h) { return 0; }
int snd_pcm_hw_params_malloc(void **p) { *p = (void *)1; return rc("malloc"); }
void snd_pcm_hw_params_free(void *p) {}
int snd_pcm_hw_params_any(void *h, void *p) { return rc("any"); }
int snd_pcm_hw_params_set_access(void *h, void *p, int a) { return rc("access"); }
int snd_pcm_hw_params_set_format(void *h, void *p, int f) { return rc("format"); }
// the loaded symbol version returns the rate it set
int snd_pcm_hw_params_set_rate_near(void *h, void *p, int r, int d) { return rc("rate") < 0 ? -22 : r; }
int snd_pcm_hw_params_set_channels(void *h, void *p, int c) { return rc("channels"); }
int snd_pcm_hw_params(void *h, void *p) { return rc("params"); }
int snd_pcm_prepare(void *h) { return rc("prepare"); }
long snd_pcm_writei(void *h, const void *b, unsigned long n) { return rc("writei") < 0 ? -32 : (long)n; }
int snd_pcm_drain(void *h) { return 0; }
int snd_pcm_recover(void *h, int e, int s) { return e; }
CEOF
gcc -w -shared -fPIC -o "$TMP/libasound.so.2" "$TMP/fake.c" || { echo "FAIL: gcc"; exit 1; }

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.io;
import std.alloc;
import std.audio.alsa;

pub fn main(): int64 {
  var h: ALSAHandle := ALSAAudioOpen();
  PrintInt(ALSASetFormat(h, 44100, 2, 16)); PrintStr(" "c);
  PrintInt(ALSAPrepare(h)); PrintStr(" "c);
  var b: int64 := alloc(64);
  PrintInt(ALSAWrite(h, b, 64)); PrintStr(" "c);
  PrintInt(ALSAClose(h)); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
FEHLER=0
pruef() { # stufe soll
  local ist; ist="$(ulimit -v 3000000; FAKE_FAIL="$1" LD_LIBRARY_PATH="$TMP" timeout 30 "$TMP/p" 2>&1)"
  if [ "$ist" = "$2" ]; then echo "PASS Fehler in '$1' -> $ist"; else echo "FAIL Fehler in '$1': '$ist' statt '$2'"; FEHLER=1; fi
}
pruef ""       "0 1 64 0"
for s in malloc any access format rate channels params; do pruef "$s" "-1 1 64 0"; done
pruef prepare  "0 -22 64 0"
pruef writei   "0 1 -32 0"
# #4053: AudioOpen reicht sein Argument an snd_pcm_open durch.
# std.audio.playback zieht libmpg123 herein, die nicht ueberall liegt; AudioOpen
# ruft daraus nichts, also genuegt eine Attrappe (wie libasound oben).
grep -oE 'extern fn mpg123_[A-Za-z0-9_]+' "$ROOT/std/audio/mpg123.lyx" | awk '{print "int "$3"(){return -1;}"}' > "$TMP/mpg.c"
gcc -w -shared -fPIC -Wl,-soname,libmpg123.so.0 -o "$TMP/libmpg123.so.0" "$TMP/mpg.c" || { echo "FAIL: gcc mpg123"; exit 1; }
cat > "$TMP/d.lyx" <<'LYXEOF'
import std.io;
import std.audio.playback;

pub fn main(): int64 {
  PrintInt(AudioOpen("hw:7,1"c)); PrintStr(" "c);
  PrintInt(AudioOpen("weg"c)); PrintStr(" "c);
  PrintInt(AudioOpen(""c)); PrintStr(" "c);
  PrintInt(AudioOpen(0 as pchar)); PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/d.lyx" --std-path="$ROOT" -o "$TMP/d" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung AudioOpen"; exit 1; }
ist="$(ulimit -v 3000000; FAKE_NAME=1 LD_LIBRARY_PATH="$TMP" timeout 30 "$TMP/d" 2>&1 | tr '\n' ' ')"
soll="[hw:7,1] 1 [weg] 0 [default] 1 [default] 1 "
if [ "$ist" = "$soll" ]; then echo "PASS AudioOpen(device)"; else echo "FAIL AudioOpen(device): '$ist' statt '$soll'"; FEHLER=1; fi
exit $FEHLER
