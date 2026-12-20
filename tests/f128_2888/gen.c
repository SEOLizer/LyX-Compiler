/* Referenzvektoren fuer std.f128 aus gcc (__float128, libquadmath) -- #2888.
 *   gcc -O1 gen.c -lquadmath -o gen && ./gen <zufallsfaelle> <seed> eingabe.txt soll.txt
 * eingabe.txt geht an tests/f128_2888/treiber.lyx, soll.txt ist die erwartete Ausgabe. */
#include <quadmath.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
typedef unsigned __int128 u128;
typedef union { __float128 f; u128 u; double d; uint64_t w[2]; } Q;
static FILE *in, *out;
static uint64_t st;
static uint64_t rnd(void) { st ^= st << 13; st ^= st >> 7; st ^= st << 17; return st; }
static Q mk(u128 u) { Q q; q.u = u; return q; }
#define U(hi, lo) (((u128)(hi) << 64) | (uint64_t)(lo))
static void hex(FILE *f, Q q) {
  if (isnanq(q.f)) q.u = U(0x7FFF800000000000ULL, 0);
  fprintf(f, "%016llx%016llx", (unsigned long long)q.w[1], (unsigned long long)q.w[0]);
}
static void text(char *t, Q q) {
  if (isnanq(q.f)) strcpy(t, "nan"); else quadmath_snprintf(t, 64, "%.35Qe", q.f);
}
static void fall(char op, Q a, Q b) {
  Q r; r.u = 0;
  switch (op) {
    case '+': r.f = a.f + b.f; break;
    case '-': r.f = a.f - b.f; break;
    case '*': r.f = a.f * b.f; break;
    case '/': r.f = a.f / b.f; break;
    case 'q': r.f = sqrtq(a.f); break;
    case 'F': r.f = (__float128)a.d; break;            /* a: f64-Bits in w[0] */
    case 'D': { Q z; z.u = 0; z.d = (double)a.f;
                if (isnanq(a.f)) z.w[0] = 0x7FF8000000000000ULL; r = z; break; }
  }
  fprintf(in, "%c ", op); hex(in, a); fputc(' ', in); hex(in, b); fputc('\n', in);
  if (op == 'D' || op == 'F') { if (op == 'D') fprintf(out, "%032llx\n", (unsigned long long)r.w[0]);
                                else { hex(out, r); fputc('\n', out); } return; }
  if (op == 'c') { int c = (isnanq(a.f) && isnanq(b.f)) ? 0 : (isnanq(a.f) || isnanq(b.f)) ? 2 : a.f < b.f ? -1 : a.f > b.f ? 1 : 0;
                   fprintf(out, "%d\n", c); return; }
  if (op == 's') { char t[64]; text(t, a); fprintf(out, "%s\n", t); return; }
  hex(out, r); fputc('\n', out);
}
static void lies(const char *t) {
  Q r; r.f = strtoflt128(t, NULL);
  fprintf(in, "f %s\n", t); hex(out, r); fputc('\n', out);
}
static Q zufall(void) {
  uint64_t art = rnd() % 8, e, hi = rnd(), lo = rnd();
  if (art == 1) { hi = 0; lo = rnd() % 3; }
  if (art == 2) { hi = ~0ULL; lo = ~0ULL - rnd() % 3; }
  if (art == 3) { lo &= ~((1ULL << (rnd() % 64)) - 1); }
  switch (rnd() % 8) {
    case 0: e = rnd() % 4; break;                 /* subnormal und knapp darueber */
    case 1: e = 32766 - rnd() % 4; break;         /* Ueberlauf */
    case 2: case 3: case 4: e = 16383 + rnd() % 240 - 120; break;
    case 5: e = 16383 - 8000 - rnd() % 400; break;
    default: e = rnd() % 32767;
  }
  return mk(U((rnd() & 1) << 63 | e << 48 | (hi & 0xFFFFFFFFFFFFULL), lo));
}
static void paar(Q a, Q b) {
  fall('+', a, b); fall('-', a, b); fall('*', a, b); fall('/', a, b); fall('c', a, b);
}
static void einzel(Q a) {
  char t[64];
  fall('q', a, a); fall('q', mk(a.u & ~((u128)1 << 127)), a);
  fall('D', a, a); fall('s', a, a); text(t, a); lies(t);
}
int main(int argc, char **argv) {
  int n = atoi(argv[1]); st = strtoull(argv[2], 0, 10) * 2654435761ULL + 1;
  in = fopen(argv[3], "w"); out = fopen(argv[4], "w");
  const uint64_t H[][2] = {
    {0, 0}, {0x8000000000000000ULL, 0}, {0x7FFF000000000000ULL, 0}, {0xFFFF000000000000ULL, 0},
    {0x7FFF800000000000ULL, 0}, {0, 1}, {0x0000FFFFFFFFFFFFULL, ~0ULL}, {0x0001000000000000ULL, 0},
    {0x7FFEFFFFFFFFFFFFULL, ~0ULL}, {0x3FFF000000000000ULL, 0}, {0x3FFF000000000000ULL, 1},
    {0x3FFEFFFFFFFFFFFFULL, ~0ULL}, {0xBFFF000000000000ULL, 0}, {0x4000000000000000ULL, 0},
    {0x4000800000000000ULL, 0}, {0x3F8E000000000000ULL, 0}, {0x3F8E000000000000ULL, 1},
    {0x3F8D000000000000ULL, 0}, {0x3FFF000000000000ULL, 2}, {0x3FFD555555555555ULL, 0x5555555555555555ULL},
    {0x3FFE000000000000ULL, 0}, {0x0000800000000000ULL, 0}, {0x3F8F000000000000ULL, 0} };
  int k = sizeof H / sizeof H[0];
  for (int i = 0; i < k; i++) {
    Q a = mk(U(H[i][0], H[i][1])); einzel(a);
    for (int j = 0; j < k; j++) paar(a, mk(U(H[j][0], H[j][1])));
  }
  const uint64_t D[] = {0, 0x8000000000000000ULL, 1, 0x000FFFFFFFFFFFFFULL, 0x0010000000000000ULL,
    0x3FF0000000000000ULL, 0x7FEFFFFFFFFFFFFFULL, 0x7FF0000000000000ULL, 0xFFF0000000000000ULL, 0x3FB999999999999AULL};
  for (int i = 0; i < 10; i++) fall('F', mk(D[i]), mk(0));
  /* Rundungsgrenzen nach f64: halbe Stufe, gerade/ungerade, Subnormale */
  const uint64_t G[][2] = {{0x3FFF000000000000ULL, 0x0800000000000000ULL}, {0x3FFF000000000000ULL, 0x0800000000000001ULL},
    {0x3FFF000000000000ULL, 0x1800000000000000ULL}, {0x43FEFFFFFFFFFFFFULL, 0xF800000000000000ULL},
    {0x3BCC000000000000ULL, 0}, {0x3BCC000000000000ULL, 1}, {0x3BCD800000000000ULL, 0}, {0x3C00FFFFFFFFFFFFULL, ~0ULL}};
  for (int i = 0; i < 8; i++) fall('D', mk(U(G[i][0], G[i][1])), mk(0));
  const char *T[] = {"0", "-0", "1", "0.1", "-12.5", "1e4932", "1.18973149535723176508575932662800702e+4932", "1.2e4932", "1e5001",
    "3.36210314311209350626267781732175260e-4932", "6.47517511943802511092443895822764655e-4966", "3e-4966", "1e-4970", "1e-5100",
    "1.0000000000000000000000000000000000962964972193617926527988971292463659", /* 1 + 2^-113: Halbe, gerade */
    "1.0000000000000000000000000000000000962964972193617926527988971292463660", "inf", "-inf", "nan",
    "100000000000000000000000000000000000000000000.000000001E-7", ".5", "5."};
  for (unsigned i = 0; i < sizeof T / sizeof T[0]; i++) lies(T[i]);
  for (int i = 0; i < n; i++) {
    Q a = zufall(), b = zufall();
    if (rnd() % 3 == 0) {                          /* nahe Exponenten: Ausloeschung */
      uint64_t e = (a.w[1] >> 48 & 0x7FFF) + rnd() % 5; if (e < 2) e = 2; e -= 2; if (e > 32766) e = 32766;
      b.w[1] = (b.w[1] & 0x8000FFFFFFFFFFFFULL) | e << 48;
    }
    if (rnd() % 8 == 0) b = mk(a.u ^ (rnd() % 4) ^ ((u128)(rnd() & 1) << 127));
    paar(a, b);
    if (i % 4 == 0) { fall('q', mk(a.u & ~((u128)1 << 127)), a); fall('D', a, a);
                      Q d; d.u = 0; d.w[0] = rnd(); fall('F', d, a); }
    if (i % 16 == 0) { char t[64]; fall('s', a, a); text(t, a); lies(t); }
  }
  return 0;
}
