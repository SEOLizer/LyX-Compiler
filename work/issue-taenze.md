# Tanzplan der offenen Issues

Stand: 2026-12-14, 162 offene Issues, lyxc 1.3.2F, Basis `origin/develop`
(1b53b22af). **Dies ist ein Standvermerk** — die Zahlen und Zuordnungen gelten
fuer diesen Tag; wer spaeter liest, misst nach, statt sie zu uebernehmen.

## Wozu

Ein „Tanz" ist eine Runde: ein Branch von `develop`, ein Nachweis, ein PR. Der
Nachweis ist der teure Teil, nicht die Aenderung — bei jeder
Codegen-Beruehrung Fixpunkt gen2 == gen3, `make test`, `make test-lyx`,
Beispiel-Sweep, Seed neu verankern (`make singularity` muss SINGULAR melden).
Fuenf Issues einzeln gefahren zahlen diesen Nachweis fuenfmal.

Gruppiert wird deshalb nach **gemeinsamer Aenderungsstelle UND gemeinsamem
Nachweisweg**, nicht nach Thema. Die Ursachenklassen aus `CLAUDE.md` sind dabei
der beste Schluessel: „die zweite Stelle wurde nicht nachgezogen", „eine
Aufzaehlung ist unvollstaendig", „stiller Default" buendeln genau die Issues,
die in derselben Funktion liegen.

## Welle A — billige Schliessungen

| Tanz | Issues | Inhalt |
|---|---|---|
| T-A1 | #3101 #3112 | Doku und Aufraeumen, kein Codegen-Nachweis |
| T-A2 | #3139 #3140 #3141 | Doku-Rueckbau; gehoert in den PR des jeweiligen Fixes (T-B4/T-B5), nicht in einen eigenen |
| T-A3 | #3016 #3017 #2896 #2530 #2808 | Praemisse nachmessen: schliessen, neu aufsetzen oder belegen |
| T-A4 | #3136 #3137 | CI- und Werkzeugerreichbarkeit |

## Welle B — stdlib: stiller Default oder falsches Ergebnis

| Tanz | Issues | Inhalt |
|---|---|---|
| T-B1 | #3104 #3105 #2993 | std.iso — eine Unit, drei Befunde |
| T-B2 | #3000 #3001 | std.net dns/http — eine Transportschicht |
| T-B3 | #3111 #3060 #3050 | std.cloud.gcp, std.pdf, std.aero.perf |
| T-B4 | #3120 #3131 #3118 #3095 | std.qbool, std.svg, std.audio, std.validate.iban |
| T-B5 | #3097 #3129 #3132 | std.thread, std.sort, std.process |
| T-B6 | #2902 #2903 | std/complex.lyx — Vorzeichen-Null und Annex G |
| T-B7 | #2899 #2900 #2904 | libm-Genauigkeit: eine Familie massgeblich machen |
| T-B8 | #2606 #2836 #2870 | win64 und macos-arm64 |
| T-B9 | #3110 #3113 #3115 #3116 | Android — ein Testaufbau, eine .so |

## Welle C — gemeinsamer IR-Weg (arm64 und riscv zusammen messen)

| Tanz | Issues | Inhalt |
|---|---|---|
| T-C1 | #2838 #2829 #3128 #3127 #3108 #2949 | fehlende Opcodes im IR-Weg, Inspect-Typerkennung |
| T-C2 | #2882 #2881 #2883 #2880 #2879 | riscv: SIMD, Zbb, Zba/Zbs, hwprobe, ISA-Achse |
| T-C3 | #2884 #2886 | riscv-Krypto |
| T-C4 | #2873 #2876 #2878 | AArch64-Merkmale |
| T-C5 | #3090 | Atomics portabel — Vorbedingung fuer std.rt |
| T-C6 | #2708 | wasm32-Restgruppen |

## Welle D — Zusagen (@...) fallen still durch

| Tanz | Issues | Inhalt |
|---|---|---|
| T-D1 | #3109 #2913 #2942 #2945 #2889 | Zusage wird angenommen, wirkt nicht → laut scheitern |
| T-D2 | #2925 #2926 #2927 #2928 #2929 | @flight_crit-Pruefung — ein Checker |
| T-D3 | #2915 #2938 #2918 #2919 | Safety-Beiwerk |
| T-D4 | #2909 #2911 #2912 #2914 #2916 #2922 #2923 #2924 | @redundant/TMR — ein Entwurf |

## Welle E — Optimierer und x86-Merkmale

| Tanz | Issues | Inhalt |
|---|---|---|
| T-E1 | #3144 #2893 #2897 #2906 | der Optimierer misst nichts und greift nirgends; #2897 zuerst |
| T-E2 | #2894 #2895 #2875 #2901 #2669 | Vektorisierer: Freigabeform, Division, FMA |
| T-E3 | #2862 #2863 #2864 #2865 #2866 #2798 #2867 | x86-Merkmals-Builtins — ein Emitter, eine Dispatch |
| T-E4 | #2663 | GHASH-Restarbeit |
| T-E5 | #2890 #2887 #2888 #2891 #2892 #2898 | Saettigung und Zahlformate |

## Welle F — Sprachfeatures

| Tanz | Issues | Inhalt |
|---|---|---|
| T-F1 | #2810 #2811 #2812 #2817 #2820 #2821 #2822 | neue Operatoren — ein Parser-, Praezedenz- und Codegen-Zug, ein ebnf.md-Bump |
| T-F2 | #2830 #2825 #2826 #2827 #2835 #2834 | Typsystem und Nullbarkeit |
| T-F3 | #2831 #2832 | Schleifen und Iteration |
| T-F4 | #2813 #2837 #2908 #2833 | Zeiger- und Speicherform, Namensraeume |
| T-F5 | #2943 | MC/DC-Laufzeitabdeckung |

## Welle G — grosse Vorhaben, je eigener Strang

| Tanz | Issues | Inhalt |
|---|---|---|
| T-G1 | #3021 #3022 #3023 #3024 #3026 #3027 #3025 #3028 | PQC auf FIPS; #3023/#3024 sind der Nachweis zu #3021/#3022 und gehoeren in denselben PR |
| T-G2 | #3010 #3011 #3018 | std.rt Stufe 1 |
| T-G3 | #3012 #3013 #3014 #3015 | std.rt Stufe 2 |
| T-G4 | #2552 #2554 #2553 #2555 | 32-Bit-Querschnitt (Kette) |
| T-G5 | #2804 #2805 #2806 #2807 | StableHLO-Ausbau |
| T-G6 | #2792 #2793 #2797 | GPU- und Beschleunigerziele |
| T-G7 | #2842 … #2853 | Numerik-stdlib; #2844 (std.sym) traegt #2843/#2845 |
| T-G8 | #2905 | ndarray/Tensor |
| T-G9 | #2877 | SVE/SVE2 — blockiert durch #2669 |

## Reihenfolgezwaenge

- #3090 (Atomics) vor T-G2/T-G3 — ohne portable Atomics ist keine
  nebenlaeufige Unit portabel.
- #2897 (`--dump-ir` zeigt den Stand VOR der Optimierung) vor #2893 und #3144:
  ohne ein Werkzeug fuer den optimierten Stand ist dort nichts nachweisbar.
- #2894 (`@fp_contract`) im selben Tanz wie #2895, nicht davor.
- T-G4 ist eine Kette: #2552 (ILP32) → #2554/#2553 → #2555.
- #2844 vor dem Rest von T-G7.
- T-A2 nach den Fixes, auf die sich der Doku-Rueckbau bezieht.

## Abdeckung

Die Zuordnung ist gegen die Issue-Liste geprueft: 162 von 162 zugeordnet, keine
Luecke, keine Doppelung ausser bewussten Verweisen (#2669 steht in T-E2 und als
Blocker in T-G9). Die Gegenprobe gehoert zum Gruppieren: beim ersten Durchgang
fielen #2867, #3110 und #3127 durch das Raster, weil sie thematisch zu keiner
Welle passten, und das faellt ohne Abgleich nicht auf.
