#!/usr/bin/env bash
# #4091: drei Fehler, die nur an "hw"-Geraeten auftraten (gemessen an ALC257):
# zweiter Clip am selben Handle -1 (-EBUSY), 96000 Hz still mit 48000 Hz,
# nach einer Pause -EPIPE. Die nachgebaute libasound.so.2 hat genau diese
# Zustaende, der Test braucht keine Soundkarte.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/fake.c" <<'CEOF'
static int running, xrun, writes;
int snd_pcm_open(void **h, const char *d, int s, int m) { *h = (void *)1; return 0; }
int snd_pcm_close(void *h) { return 0; }
int snd_pcm_hw_params_malloc(void **p) { *p = (void *)1; return 0; }
void snd_pcm_hw_params_free(void *p) {}
int snd_pcm_hw_params_any(void *h, void *p) { return 1; }
int snd_pcm_hw_params_set_access(void *h, void *p, int a) { return 0; }
int snd_pcm_hw_params_set_format(void *h, void *p, int f) { return 0; }
int snd_pcm_hw_params_set_rate_near(void *h, void *p, int r, int d) { return r > 48000 ? 48000 : r; }
int snd_pcm_hw_params_set_channels(void *h, void *p, int c) { return 0; }
int snd_pcm_hw_params(void *h, void *p) { return running || xrun ? -16 : 0; }
int snd_pcm_prepare(void *h) { xrun = 0; running = 0; return 0; }
// der dritte Schreibaufruf trifft auf einen Unterlauf
long snd_pcm_writei(void *h, const void *b, unsigned long n) {
  if (++writes == 3) xrun = 1;
  if (xrun) return -32;
  running = 1; return (long)n;
}
int snd_pcm_drain(void *h) { running = 0; xrun = 0; return 0; }
int snd_pcm_recover(void *h, int e, int s) { if (e != -32) return e; xrun = 0; return 0; }
CEOF
gcc -w -shared -fPIC -o "$TMP/libasound.so.2" "$TMP/fake.c" || { echo "FAIL: gcc"; exit 1; }

cat > "$TMP/p.lyx" <<'LYXEOF'
import std.io;
import std.alloc;
import std.audio.alsa;

pub fn main(): int64 {
  var h: ALSAHandle := ALSAAudioOpen();
  var b: int64 := alloc(64);
  PrintInt(ALSASetFormat(h, 96000, 2, 16)); PrintStr(" "c);  // Geraet kann nur 48000
  PrintInt(ALSASetFormat(h, 48000, 2, 16)); PrintStr(" "c);
  PrintInt(ALSAWrite(h, b, 64)); PrintStr(" "c);
  PrintInt(ALSASetFormat(h, 44100, 2, 16)); PrintStr(" "c);   // zweiter Clip
  PrintInt(ALSAWrite(h, b, 64)); PrintStr(" "c);
  PrintInt(ALSAWrite(h, b, 64)); PrintStr(" "c);              // Unterlauf
  PrintInt(ALSAWriteGeneric(h, b, 64, 2, 16)); PrintStr(" "c);
  PrintStr("\n"c);
  return 0;
}
LYXEOF
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/c.log" 2>&1 || { cat "$TMP/c.log"; echo "FAIL: Uebersetzung"; exit 1; }
ist="$(ulimit -v 3000000; LD_LIBRARY_PATH="$TMP" timeout 30 "$TMP/p" 2>&1)"
soll="-1 0 64 0 64 64 64 "
[ "$ist" = "$soll" ] && { echo "PASS zweiter Clip, Unterlauf, fremde Rate: $ist"; exit 0; }
echo "FAIL: '$ist' statt '$soll'"; exit 1
