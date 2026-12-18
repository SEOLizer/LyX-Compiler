# Android Backend — Status & Fahrplan

## 1. Übersicht

Android läuft auf dem Linux-Kernel — ARM64 als Primärziel, x86_64 für
Emulatoren. Lyx hatte schon ein Linux-ARM64-Backend und einen ELF-Writer; die
Lücken zur lauffähigen `.so` waren **Bionic-ABI**, die **JNI-Brücke**, das
**APK-Packaging** und ein Reihe halbfertiger IR-Pipeline-Stubs, die
WP-AND-Verifikation aufdeckte.

```
Ziel-Architektur:  ARM64 (aarch64-linux-android)  ← Primär
                   x86_64 (x86_64-linux-android)  ← Emulator/Testing
Branch:            feat/android-backend           (22 commits, S3==S4)
Letzte Messung:    2026-12-13, lyxc 1.3.2D        ← Abschnitte 2 und 4
```

---

## 2. Aktueller Stand

| Komponente | Status |
|---|---|
| `--target=android-arm64` / `android-x86_64` | ✅ |
| ET_DYN `.so` Output (`--shared`) | ✅ strukturell vollständig |
| Symbol-Export `@export` + JNI-Mangling `@jni(class=…, method=…)` | ✅ |
| Bionic-ABI-Compliance (Stack-Alignment, no x18, no TPIDR_EL0) | ✅ |
| `.note.android.ident` + `.eh_frame` + `.eh_frame_hdr` + PT_GNU_EH_FRAME | ✅ |
| `.rela.dyn` mit `R_AARCH64_RELATIVE` Relocations | ✅ |
| `.data`-Section mit globalen Variablen + Init-Werten | ✅ |
| `@export`-Funktionen aus `import std.android.jni` direkt aufrufbar | ✅ (User-Function-Call + Import-Body-Lowering) |
| `_indirect_call_N(fnPtr, …)` für JNIEnv-VTable-Calls | ✅ |
| Forward-References zwischen Top-Level-Funktionen | ✅ |
| Korrekte Codegen für `return a + b` (Param-Spill + retVal→x0) | ✅ |
| Android-Stdlib: `std/android/{log, jni, asset, sensor, input, native_window, looper, native_activity, app_glue, gles2, manifest_gen, random, restrictions, ioctl, zip_writer, apk_builder}` | ✅ |
| AndroidManifest.xml-Generator + Pure-Lyx ZIP-Writer + APK-Builder | ✅ |
| `make singularity` (S3 == S4 bit-identisch) | ✅ über alle 22 Commits |
| Externe Library-Calls via PLT (libandroid, libGLESv2, libEGL, …) | ❌ [#3110](https://github.com/SEOLizer/LyX-Compiler/issues/3110) — **nicht mehr der einzige Blocker**: ein Android-Programm ohne `--shared` hat keine Sektionskoepfe (`e_shentsize` 0, Messung 2026-12-18 mit readelf; bionic meldet `unsupported e_shentsize: 0x0`) |
| String-Literals in eigener `.rodata`-Section | ❌ [#3113](https://github.com/SEOLizer/LyX-Compiler/issues/3113) — aber **kein Blocker**: die Literale liegen in `.text` und funktionieren (unter `qemu-aarch64` nachgewiesen) |
| NDK / Emulator End-to-End-Loadtest | ❌ [#3115](https://github.com/SEOLizer/LyX-Compiler/issues/3115) — **Werkzeuge sind lokal vorhanden**, es fehlt der Testaufbau |
| `@jni` prüft seine Argumente nicht | ❌ [#3116](https://github.com/SEOLizer/LyX-Compiler/issues/3116) — unquotiert (`class=com.example.X`) wird kommentarlos angenommen und das Mangling verworfen |

> **Nachgemessen am 2026-12-13 mit lyxc 1.3.2D.** Die Statuszeilen darüber sind
> stichprobenartig gegengeprüft; die vier offenen Punkte tragen jetzt
> Issue-Nummern. Abschnitt 4 ist dabei deutlich kürzer geworden — fünf der dort
> gelisteten Work-Packages waren längst erledigt.

---

## 3. Branch-Inhalt

### Erledigte Work-Packages (WP-AND-01..08)

| Commit | Was |
|---|---|
| `fbaea30` | **WP-AND-01** Android-Targets registriert (`--target=android-arm64`/`-x86_64`/`-android`) |
| `5163b27` | **WP-AND-02 Phase A** ET_DYN `.so` mit `.dynamic`/`.dynsym`/`.dynstr`/`.hash`, SONAME, 3 PT_LOAD/PT_DYNAMIC headers |
| `14bb5ff` | **WP-AND-02 Phase B** `@export`-Annotation → echte `STB_GLOBAL\|STT_FUNC` Symbol-Tabelle |
| `74ed6f0` | **WP-AND-02 Phase B2** `@jni(class=…, method=…)` Annotation + `Java_<class>_<method>` Mangling |
| `2598046` | **WP-AND-02 Phase C** `R_AARCH64_RELATIVE` Infrastruktur, `_emitLoadGlobalPIC` Literal-Pool |
| `c1bf62e` | **WP-AND-03** Bionic-ABI-Audit + `.note.android.ident` + DWARF CFI in `.eh_frame` + `.eh_frame_hdr` + PT_GNU_EH_FRAME |
| `a68f11c` | **WP-AND-04** `std/net/internal/syscalls_android` + `std/android/restrictions` + `random` + `ioctl` Konstanten |
| `e9c8b37` | **WP-AND-05 Phase A** `std/android/jni.lyx`: 40+ Type-Aliases, JNIEnv-VTable-Slot-Katalog |
| `6f1b908` | **WP-AND-06** `std/android/log` (voll funktional via stderr) + asset/sensor/input/native_window (Konstanten + Struct-Layouts) |
| `d2d5362` | **WP-AND-07** NativeActivity-Scaffolding: looper/native_activity/app_glue + GLES2-Konstanten + Manifest-Generator |
| `60ce79b` | **WP-AND-08** Pure-Lyx `std/android/zip_writer` + `apk_builder` + End-to-End-Demo |

### Upstream-Pipeline-Fixes (entdeckt + behoben während WP-AND-Arbeit)

| Commit | Was |
|---|---|
| `e30cfa8` | `_indirect_call_0..4` Builtin-Familie + JNI-Wrapper in `std/android/jni.lyx` (`JNI_GetVersion`, `JNI_NewStringUTF`, 17 weitere) |
| `a291f05` | User-Function-Call Lowering: `lowerCall` Inline-Lookup im `funcBuffer` + `_addFunc` mit echter Namens-Speicherung |
| `ba23ac2` | `lowerModule` walkt `NK_IMPORT`-Knoten, lädt+parsed Datei, swappt `src/nodes`, rekursiert |
| `b82acb0` | `NK_IDENT` (Parameter-Lookup über `curFunc`-Param-Chain) + `NK_BINOP` (echte `IRO_ADD`/`SUB`/`MUL`/`CMP_*`/…) |
| `43028bf` | `NK_VAR_DECL` allokiert Slot + `IRO_STORE_LOCAL` mit Init + per-function `localNameBuf` |
| `1060c98` | Top-Level `NK_VAR_DECL` → `globalNameBuf`; `NK_IDENT` Fallback auf Globals |
| `f43b519` | `IRO_LOAD_GLOBAL` end-to-end: `emit_arm64` emittiert PIC Literal-Pool mit `globalRelocBuf`-Tracking, `writeELFSharedLib` schreibt `.data`-Section + R_AARCH64_RELATIVE pro Slot, Cross-Module-Globals via IR-Stringtabelle |
| `eb19e5a` | `NK_UNOP`: `IRO_NEG`/`IRO_NOT`/`IRO_BITNOT` werden emittiert |
| `76de413` | Param-Spill im Prolog (x0..x7 → Slot 0..N-1) + `retValTemp` → x0 vor Epilog |
| `65128ad` | Slot-Allocator-Reordering: Params bekommen 0..N-1 sauber, retValTemp danach (war Slot-0 Kollision) |
| `13f6bb3` | Forward-References: `lowerModule`-Pre-Pass registriert alle Funcs vor Body-Pass, `emit_arm64.applyPatches` mit `labelId=-2` Marker + finalem Pass am Ende von `emit()` |

---

## 4. Offene Work-Packages

### 🔴 Echte Blocker für "läuft auf Android-Gerät"

Nach der Messung vom 2026-12-13 ist davon **einer** übrig: WP-AND-09. WP-AND-10
ist erledigt (nur noch Hygiene), bei WP-AND-11 fehlt der Testaufbau, nicht die
Werkzeuge.

> **Nicht blockiert, entgegen erstem Anschein: der Symbol-Export.** Ein blosses
> `pub fn` landet nicht in `.dynsym` — das ist Absicht. Mit `@export` bzw.
> `@jni(class="com.example.MyClass", method="nativeAdd")` stehen die Symbole als
> `FUNC GLOBAL` drin, beim Beispiel `examples/android/jni_native_add.lyx` korrekt
> als `Java_com_example_MyClass_*` gemangelt (nachgemessen mit dem NDK-eigenen
> `llvm-readelf`). Ich bin darauf selbst hereingefallen und hatte dafür ein Issue
> angelegt, das sich als gegenstandslos erwies (#3114, geschlossen). Was bleibt,
> ist eng: die **unquotierte** Schreibweise `@jni(class=com.example.X, method=y)`
> wird kommentarlos angenommen und verwirft das Mangling
> ([#3116](https://github.com/SEOLizer/LyX-Compiler/issues/3116)).

#### WP-AND-09: PLT-Infrastruktur für externes Library-Linking → [#3110](https://github.com/SEOLizer/LyX-Compiler/issues/3110)

**Aufwand:** 8–15h. **Blockiert:** alle libandroid/libGLESv2/libEGL/liblog-Calls.

- ARM64-Codegen für `R_AARCH64_GLOB_DAT` (GOT-Einträge für externe Globals)
- ARM64-Codegen für `R_AARCH64_JUMP_SLOT` (PLT-Einträge für externe Funktionen)
- `.rela.plt` Sektion + GOT-Tabelle im `writeELFSharedLib`
- `.dynamic` Erweiterung: `DT_PLTREL`, `DT_JMPREL`, `DT_PLTGOT`, `DT_PLTRELSZ`
- `DT_NEEDED` Einträge pro extern verlinktes Lib
- Frontend: `@extern fn` Annotation oder Schlüsselwort, die das Frontend triggert,
  ein Symbol als unresolved zu markieren statt es zu lowern
- `_indirect_call_N` als Fallback bleibt; PLT ist nur die transparente Lösung

Mit PLT würden die auskommentierten Function-Wrapper in den Android-Units
aktiviert — alle Konstanten und Struct-Layouts dafür sind schon da. Gezählt am
2026-12-13 sind das **101 Signaturen in 8 Units**, die heute **null Funktionen**
exportieren:

| Unit | auskommentierte Signaturen |
|---|---|
| `std/android/gles2.lyx` | 23 |
| `std/android/input.lyx` | 18 |
| `std/android/sensor.lyx` | 17 |
| `std/android/asset.lyx` | 12 |
| `std/android/native_window.lyx` | 11 |
| `std/android/looper.lyx` | 9 |
| `std/android/app_glue.lyx` | 6 |
| `std/android/native_activity.lyx` | 5 |

Zum Vergleich die Units, die tragen: `jni` 18 Funktionen, `log` 7,
`manifest_gen` 2, `random` 2, dazu `zip_writer` und `apk_builder` mit 4 bzw. 7
**Klassenmethoden** (in `pub type … = class`, deshalb bei einem `grep '^pub fn'`
unsichtbar).

Reihenfolge für den Nachweis: erst PLT, dann **eine** Unit freischalten —
`asset` bietet sich an (12 Signaturen, kein Grafikstack, mit `adb` prüfbar) —,
danach die übrigen entlang ihrer Abhängigkeit
(`looper` → `input` → `native_window` → `native_activity` → `app_glue` → `gles2`).

#### ~~WP-AND-10: String-Literals landen tatsächlich in der `.so`~~ → erledigt, Rest umgewidmet

**Nachgemessen 2026-12-13 (lyxc 1.3.2D): die Bytes sind drin und funktionieren.**
`PrintLn("HalloVonLyx"c)` für `--target=android-arm64 --shared` legt das Literal
bei Offset 4124 ab, und ein arm64-Erzeugnis gibt es korrekt aus:

```
$ lyxc --std-path=. --target=linux-arm64 s1.lyx -o s1_arm && qemu-aarch64 ./s1_arm
HalloVonLyx
```

Der im alten Text vorgeschlagene Weg (`.rodata` + `R_AARCH64_RELATIVE`) ist dafür
**nicht nötig**: die `.so` enthält gar keine Relozierung (`readelf -r`), die
Adressierung ist also PC-relativ und damit schon positionsunabhängig.

Was offen bleibt, ist kein Funktionsmangel, sondern Hygiene — **eigene
`.rodata`-Section** ([#3113](https://github.com/SEOLizer/LyX-Compiler/issues/3113)):
Literale liegen heute in `.text` (0x1000–0x2110), also in einer ausführbaren
Section; das widerspricht W^X, macht Disassemblate an diesen Stellen unlesbar und
verhindert Deduplizierung gleicher Literale.

#### WP-AND-11: NDK/Emulator End-to-End-Test

**Aufwand:** 1–2h + Iteration. **Der Vorbehalt „Tooling nicht lokal" ist
hinfällig** — nachgesehen am 2026-12-13
([#3115](https://github.com/SEOLizer/LyX-Compiler/issues/3115)):

```
~/Android/Sdk/ndk/30.0.16248370     NDK r30 (llvm-readelf unter toolchains/llvm/prebuilt/linux-x86_64/bin/)
~/Android/Sdk/platform-tools/adb    adb 1.0.31
~/Android/Sdk/emulator              AVD: nexus_api36
/usr/bin/qemu-aarch64               arm64-Binaries ohne Gerät startbar
```

Was fehlt, ist der Testaufbau, nicht die Werkzeuge. Sinnvoll in drei Stufen, die
ersten beiden sofort lieferbar und unabhängig voneinander:

1. **qemu-Stufe** — statisches arm64-Erzeugnis bauen, laufen lassen, Ausgabe
   vergleichen. Gehört als Datei nach `tests/`, damit es bei jedem Lauf mitgeht.
   (Hier bereits manuell durchgeführt, siehe WP-AND-10.)
2. **readelf-Stufe** — `.so` mit dem **NDK-eigenen** `llvm-readelf` gegen eine
   Erwartungsliste prüfen (Sections, `DT_NEEDED`, `.dynsym`). Fällt heute an
   genau einer Stelle durch, nämlich `DT_NEEDED` → damit ist sie zugleich der
   Fortschrittsanzeiger für WP-AND-09.
3. **Emulator-Stufe** — Minimal-App, `.so` einbetten, `adb install`, Logcat,
   Nachweis `Java_com_example_MyClass_nativeAdd(3, 4) == 7`. Hängt an
   WP-AND-09, sonst an nichts: der Symbol-Export funktioniert (siehe unten).

### 🟡 Substantielle TODOs (jeder isoliert lieferbar)

#### ~~WP-AND-12 bis WP-AND-15~~ → alle vier erledigt (nachgemessen 2026-12-13, lyxc 1.3.2D)

| WP | Alte Beschreibung | Messung |
|---|---|---|
| **WP-AND-12** | `&x` fällt durch zum `loaded value`-Stub | Die Adresse eines Locals schreibt man in Lyx als `@x`. `var p: int64 := @x; return peek64(p);` übersetzt für `--target=android-arm64` und liefert unter `qemu-aarch64` den erwarteten Wert (rc 7 bei `x := 7`). Vgl. #2116, geschlossen |
| **WP-AND-13** | `var x: int64 := compute()` defaultet auf 0 | Ein globaler Initialisierer aus einem Funktionsaufruf trägt: `var g: int64 := rechne();` mit `rechne()` = `6 * 7` gibt `42` aus |
| **WP-AND-14** | `sys_getrandom` fehlt als Builtin | Der Name ist registriert und übersetzt für x86-64 **und** `android-arm64`. Ob `random.lyx` ihn schon statt des `/dev/urandom`-Umwegs nutzt, ist damit noch nicht gesagt — das wäre der verbliebene Rest, falls jemand den FD-Roundtrip sparen will |
| **WP-AND-15** | `.so` hat `e_shnum=0` | `readelf -h` meldet **13 Section-Header** (`Number of section headers: 13`), darunter `.text`, `.dynsym`, `.dynstr`, `.hash`, `.rela.dyn`, `.eh_frame_hdr`, `.eh_frame`, `.dynamic`, `.got`, `.data`. Vgl. #2117, geschlossen |

#### WP-AND-16: Pure-Lyx AXML-Encoder

**Aufwand:** 6h. Ersetzt `aapt2 compile && aapt2 link` für `.so`-only Apps.
Binary-AXML-Format: String-Pool + Resource-Map + XML-Tree mit Namespace-
Handling. Eigenes Modul `std/android/axml_encoder.lyx` parsed
`AndroidManifest.xml`-Text und produziert die Binärform.

#### WP-AND-17: Pure-Lyx classes.dex Stub-Generator

**Aufwand:** 5h. Ersetzt `javac + d8`. Minimal-Dex mit einer leeren
Stub-Klasse, mit korrektem Dex-Header (magic, checksum, sha1, sizes),
String-Pool, Type-IDs, Method-IDs, Class-Defs. Modul `std/android/dex_gen.lyx`.

#### WP-AND-18: Pure-Lyx APK-Signing

**Aufwand:** 3–5h. v1 JAR Signing oder v2 (APK Signature Scheme v2).
- v1: SHA-1 jeder Entry, MANIFEST.MF + CERT.SF + CERT.RSA (PKCS#7)
- v2: SHA-256 + Signing-Block zwischen ZIP-Entries und Central Directory
- Crypto: SHA-1/SHA-256 sind in `std/crypto/` schon vorhanden; RSA-Signing
  braucht neue Module (asn.1 encoding für PKCS#7)

#### WP-AND-19: `adb install` Wrapper + CLI-Integration

**Aufwand:** 1–2h. Pure-Lyx, nur `exec("adb", ["install", "-r", path])`.
- `std/android/adb.lyx` mit `AdbInstall(path)`, `AdbUninstall(pkg)`,
  `AdbLogcat(filter)`, `AdbShell(cmd)`
- `lyxc --install` Flag der die fertige APK direkt aufs Gerät schiebt

#### WP-AND-20: Binder IPC

**Aufwand:** 5–8h. Android-spezifisches Protokoll für Service-Calls.
- `/dev/binder` Open + `ioctl` für BINDER_WRITE_READ
- Parcel-Format für Method-Arguments
- Service-Manager-Lookup (via Binder-Handle 0)
- `std/android/binder.lyx` Modul; zusätzliche `BINDER_*` Konstanten in
  `std/android/ioctl.lyx` schon vorbereitet

> **Stand 2026-12-13:** WP-AND-16 bis WP-AND-20 sind unverändert offen —
> `std/android/{axml_encoder,dex_gen,adb,binder}.lyx` existieren nicht, und
> `lyxc --help` kennt kein `--install`. WP-AND-21 hängt weiterhin an WP-AND-09.

#### WP-AND-21: Vulkan-Bindings

**Aufwand:** 5h. Hunderte Konstanten + Struct-Layouts.
Wartet auf WP-AND-09 (PLT) damit `libvulkan.so` callbar wird.

### 🟢 Polishing

| WP | Beschreibung | Aufwand |
|---|---|---|
| WP-AND-22 | `IRO_FUNC_EXIT` als bewusste IR-Op statt impliziter Epilogue | 30 min |
| WP-AND-23 | Import-Deduplizierung in `ir_lower.lowerModule` | 30 min |
| WP-AND-24 | Forward-Refs im nested-scope (nicht nur top-level) | 1–2h |
| WP-AND-25 | `IRO_LOAD_GLOBAL` für **executable**-Mode (aktuell nur Shared-Lib funktional) | 1h |
| WP-AND-26 | DT_INIT/DT_FINI in `.dynamic` für Modul-Init-Hooks | 1–2h |

---

## 5. Cross-Kompilierungs-Toolchain

Für native Tests auf dem Entwicklungsrechner (nicht auf Gerät):

```bash
# Android NDK — auf diesem Rechner installiert ist r30 (Stand 2026-12-13)
export ANDROID_NDK=~/Android/Sdk/ndk/30.0.16248370
export TOOLCHAIN=$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64

# Lyx kompiliert für Android ARM64
./lyxc hello.lyx --target=android-arm64 --shared --android-api=26 -o libhello.so

# arm64-Erzeugnis ohne Gerät laufen lassen — schnellster Prüfweg
./lyxc hello.lyx --target=linux-arm64 -o hello_arm && qemu-aarch64 ./hello_arm

# Prüfen mit NDK-readelf (2026-12-13 benutzt: bestätigt dieselben Befunde wie
# das System-readelf, taugt also als Gegenprobe)
$TOOLCHAIN/bin/llvm-readelf -d libhello.so
$TOOLCHAIN/bin/llvm-readelf -r --use-dynamic libhello.so
$TOOLCHAIN/bin/llvm-readelf -W --syms libhello.so

# Komplette APK-Pipeline (Phase A funktional)
./lyxc --target=android-arm64 --shared --android-api=26 myapp.lyx -o libmyapp.so
./lyxc -o gen_manifest examples/android/manifest_demo.lyx
./gen_manifest > AndroidManifest.xml
aapt2 link -o myapp.unsigned.apk --manifest AndroidManifest.xml \
  -I $ANDROID_SDK/platforms/android-34/android.jar
# WP-AND-08 ApkBuilder kann die APK auch direkt zusammenstellen
apksigner sign --ks debug.keystore --ks-pass pass:android \
  --out myapp.apk myapp.unsigned.apk
adb install -r myapp.apk
```

---

## 6. Mindestversionsstrategie

| API-Level | Android-Version | Grund |
|---|---|---|
| API 21 | Android 5.0 | 64-Bit ARM64 Pflicht |
| API 23 | Android 6.0 | `getrandom` Syscall verfügbar |
| API 26 | **Android 8.0** | **Empfohlenes Minimum**, Default für `--android-api` |
| API 28 | Android 9.0 | `memfd_create` verfügbar |
| API 30 | Android 11 | `pidfd_open` verfügbar |
| API 34 | Android 14 | Target-SDK in `manifest_gen` Default |

---

## 7. Siehe auch

- `src/lyxc.lyx` — zentraler ELF-Header-Writer + `writeELFSharedLib`
- `src/backend/arm64/emit_arm64.lyx` — ARM64-Codegen mit Bionic-ABI-Audit-Kommentaren
- `src/ir_lower.lyx` — IR-Pipeline (NK_IDENT/BINOP/UNOP/VAR_DECL/CALL/LOAD_GLOBAL nach den Upstream-Fixes funktional)
- `std/android/` — 16 Lyx-Module: JNI-Typen, Logger, Asset/Sensor/Input/Window-Konstanten, NativeActivity-Scaffolding, Looper, GLES2, Manifest-Generator, ZIP/APK-Writer.
  **Achtung beim Lesen:** acht davon tragen heute nur Konstanten und Struct-Layouts
  und exportieren keine Funktion (siehe Tabelle unter WP-AND-09); `zip_writer` und
  `apk_builder` dagegen arbeiten, ihre API steckt in Klassenmethoden
- `examples/android/jni_native_add.lyx` — **die Vorlage für `@jni`**, inklusive der
  quotierten Schreibweise; wer Symbol-Export sucht, fängt hier an, nicht bei `pub fn`
- `std/net/internal/syscalls_android.lyx` — Android-Netzwerk-Syscall-Wrapper + Restriction-Stubs
- `examples/android/` — `jni_native_add.lyx`, `jni_callback_inline.lyx`,
  `jni_callback_local.lyx`, `manifest_demo.lyx`, `build_apk_demo.lyx`

> **Nachtrag 2026-12-13 (lyxc 1.3.2D).** Abschnitte 2, 4 und 5 sind gegen den
> Baum nachgemessen. Ergebnis in Kurzform: von den drei „echten Blockern" blieb
> einer (WP-AND-09, PLT → #3110); WP-AND-10 ist erledigt und als `.rodata`-Hygiene
> umgewidmet (Rest jetzt in #3110); bei WP-AND-11 sind die Werkzeuge längst da, es fehlt der
> Testaufbau (#3115); WP-AND-12 bis WP-AND-15 waren bereits erledigt und standen
> nur noch als offen in der Liste. Neu dazugekommen ist eine kleine Sache am
> `@jni`-Attribut (#3116). Wer die Datei das nächste Mal anfasst: die Statuszeilen
> sind Behauptungen, bis sie jemand misst — die vier Messbefehle stehen in
> Abschnitt 5.
>
> **Hinweis:** Seit Singularität (2026-03-30) ist der FPC-Bootstrap
> (`compiler/`, `bootstrap/`) Geschichte. Sämtlicher Compilercode liegt in
> `src/` als Lyx-Quellen; gebaut wird durch `src/lyxc_bootstrap` (das
> singularitäts-verifizierte Seed-Binary).
