# Root Makefile — Lyx Bootstrap Compiler
#
# Der Lyx-Compiler ist vollständig selbstkompilierend (100% self-hosted).
# Quelle:  src/lyxc.lyx
# Seed:    src/lyxc_bootstrap  (singularitätsverifiziertes Binary)
#
# Der Seed muss neu verankert werden, sobald sich die AUSGABE des Codegens
# ändert — nicht erst beim Versionsbump. `make singularity` ist der Detektor:
# S3 (Seed → Quelle) und S4 (S3 → Quelle) laufen dann auseinander, weil S3 die
# Bytes des alten Codegens trägt. Der Seed war bis 1.0.12A auf 1.0.7B stehen
# geblieben und belegte damit nichts mehr (#1167). Verankern heißt: den
# Fixpunkt (gen2 == gen3 == gen4) nach src/lyxc_bootstrap kopieren, dann
# `make singularity` — sie muss SINGULAR melden.

SEED := src/lyxc_bootstrap
SRC  := src/lyxc.lyx

# WP-LIC-12: 0 = Lizenzprüfung aus (Dev-Default), 1 = Lizenzprüfung an (Release)
LYXC_LICENSE_REQUIRED ?= 0

UNITS_SRC := $(shell find std  -name "*.lyx" | sort)
DATA_SRC  := $(shell find data -name "*.lyx" | sort)

VERSION   := 1.2.56C
VERSION_DATE := 2026-12-03
DEB_NAME  := lyxc-$(VERSION).deb
PKG_DIR   := lyx-compiler
# #2499: Die Vorkompilate liegen je Architektur. Sobald eine .lyu Maschinencode
# traegt (#2146), gilt sie fuer genau ein Ziel -- ein gemeinsames Verzeichnis
# liesse den zweiten Bau den ersten ueberschreiben, und zwar lautlos.
#
# Die Namen kommen aus LyuArchName (src/lyu_reader.lyx) und stehen dort EINMAL:
# sie sind nicht nur Text in Meldungen, sondern Teil des Pfads, den der
# Aufloeser absucht. tests/arch_ablage_2499_test.sh haelt Makefile und
# LyuArchName gegeneinander.
#
# LYU_ARCH ist der Verzeichnisname, LYU_TARGET das passende --target. Fuer
# x86_64 bleibt --target leer (Standardziel).
LYU_ARCH   ?= x86_64
LYU_TARGET ?=
# #2499: Die Vorkompilate des Pakets tragen das Objektabbild (#2146). Erst
# damit traegt sich das Paket selbst: ohne Abbild scheitert ein Programm, das
# NUR gegen den Paketbaum uebersetzt, an "stammt aus einer .lyu ohne
# Objektcode" und braucht die Quellen aus dem LPM-Paket std.
#
# Gemessen bei 500 von 500 Units ohne Fehlschlag: Baum 2,4 MB -> 26 MB,
# fertiges Paket 1,5 MB -> rund 2,0 MB. Der Baum wird elfmal groesser, das
# Paket nur um ein Drittel -- die Abbilder komprimieren gut. Vor dem Schnitt
# aus #2146 Stufe C2b waeren es 101 MB im Baum gewesen; DANN war die
# Voreinstellung "aus" richtig, jetzt nicht mehr.
#
# Ueberschreibbar: `make package LYU_OBJCODE=` baut ohne Abbilder.
LYU_OBJCODE ?= --with-objcode

# #2536: WELCHE Baeume `deb` und `package` ausliefern. Ein Name je Architektur,
# wie LyuArchName ihn schreibt.
#
# Die Vorgabe ist x86_64 ALLEIN, und das ist eine gemessene Entscheidung, keine
# Bequemlichkeit: der lyxos-Baum ist installiert 274 MB gross gegen 2,4 MB bei
# x86_64, weil seine .lyu den IR-Abschnitt tragen. Gepackt faellt das nicht auf
# (64,5 MB Rohdaten -> 678 KB xz, also 1,05 %) -- der Preis liegt vollstaendig
# auf der Platte des Nutzers. Solange der IR-Abschnitt das RAM-Layout verbatim
# traegt (#2538: zwei Drittel Nullbytes), ist das zu teuer fuer eine Vorgabe.
#
#   make deb LYU_BAEUME="x86_64 lyxos"    beide Baeume
#
# Nach #2538 (Feldmaske + Varint, gemessen -66 %) gehoert diese Vorgabe neu
# entschieden -- dann mit der dann gueltigen Zahl, nicht mit dieser.
LYU_BAEUME ?= x86_64

UNITS_DST := $(PKG_DIR)/usr/include/lyx/units/$(LYU_ARCH)/std
DATA_DST  := $(PKG_DIR)/usr/include/lyx/units/$(LYU_ARCH)/data
BIN_DST   := $(PKG_DIR)/usr/local/bin
SHARE_DST := $(PKG_DIR)/usr/share/lyx

UNITS_LYU := $(patsubst std/%.lyx,  $(UNITS_DST)/%.lyu, $(UNITS_SRC))
DATA_LYU  := $(patsubst data/%.lyx, $(DATA_DST)/%.lyu,  $(DATA_SRC))

# #2622: Die Musterregeln weiter unten nennen als Abhaengigkeit nur die eigene
# .lyx und den Compiler. Die IMPORTE fehlten -- eine Aenderung an
# std/net/tls13.lyx liess std/net/http.lyu und std/cloud/s3.lyu weiter als
# aktuell gelten, und die Drift war nicht am Rueckgabewert sichtbar, sondern
# erst am sha256 gegen einen Neubau (gemessen 2026-11-22).
#
# tools/unit_deps.sh traegt sie nach: je Vorkompilat die TRANSITIVE Huelle der
# importierten QUELLEN. Dass es die Quellen sind und nicht die .lyu daneben,
# ist gemessen und nicht angenommen -- der Bau ruft `--std-path=.`, und der
# Aufloeser bevorzugt .lyx vor .lyu (strace: beim Uebersetzen von http.lyx
# oeffnet lyxc tls13.lyx und von dort tls12/tls_kern/tls_config).
#
# Die erzeugten Regeln verweisen auf $(UNITS_DST)/$(DATA_DST) und gelten damit
# fuer JEDEN Unit-Baum: aufgeloest wird erst beim Einlesen, mit dem dann
# gueltigen LYU_ARCH. Erzeugen kostet 0,1 s ueber alle 498 Units.
UNIT_DEPS := build/unit_deps.mk

$(UNIT_DEPS): tools/unit_deps.sh $(UNITS_SRC) $(DATA_SRC)
	@mkdir -p $(dir $@)
	@bash tools/unit_deps.sh > $@.neu
	@mv -f $@.neu $@

# Erst nach .neu, dann umbenennen: ein abgebrochener Lauf darf keine halbe
# Abhaengigkeitsdatei hinterlassen, die anschliessend als gueltig eingelesen
# wird. Der Bindestrich vor include ist noetig, damit `make clean` in einem
# frischen Checkout raeumt statt an der fehlenden Datei zu scheitern.
-include $(UNIT_DEPS)

.PHONY: build bootstrap singularity test test-messung test-external test-lyxos test-lyx-integration test-known-red snapshot snapshot-update clean package precompile-units install-bin install-data lic_build_flags keygen deb dist dist-win64 dist-linux

# ── Compiler bauen ────────────────────────────────────────────────────────────

# Build-Flag-Datei schreiben (immer vor der Kompilierung)
lic_build_flags:
	@printf 'pub con LYXC_LICENSE_REQUIRED: int64 := %s;\n' $(LYXC_LICENSE_REQUIRED) > src/lic_build_flags.lyx

# #1170: src/crypto/lic_secret.lyx ist gitignoriert, wird zum Uebersetzen der
# Compilerquelle aber gebraucht. Ein frischer Checkout scheiterte deshalb mit
# vier sema-Fehlern ("undefined function 'lic_getMasterSecret'" und Geschwister),
# und die CI konnte ihre eigene Bootstrap-Pruefung nicht ausfuehren.
#
# Fehlt die Datei, tritt die committete Entwicklungsvorgabe an ihre Stelle. Der
# Hinweis dazu ist Absicht: der Unterschied zwischen Dev- und Release-Bau soll
# im Protokoll stehen und nicht daran haengen, ob jemand eine Datei lokal hat.
# Fehlt auch die Vorgabe, wird das gemeldet statt es den Compiler mit vier
# Folgefehlern quittieren zu lassen.
lic_secret:
	@if [ ! -f src/crypto/lic_secret.lyx ]; then \
		if [ -f src/crypto/lic_secret.dev.lyx ]; then \
			cp src/crypto/lic_secret.dev.lyx src/crypto/lic_secret.lyx; \
			echo "Hinweis: src/crypto/lic_secret.lyx fehlte — Entwicklungsvorgabe eingesetzt"; \
			echo "         (Testvektor-Werte, NICHT fuer ein Release)."; \
			echo "         Echte Werte erzeugen: python3 tools/gen_lic_secret.py"; \
		else \
			echo "FEHLER: src/crypto/lic_secret.lyx fehlt, und die Vorgabe"          >&2; \
			echo "        src/crypto/lic_secret.dev.lyx ist ebenfalls nicht da."     >&2; \
			echo "        Erzeugen mit: python3 tools/gen_lic_secret.py"             >&2; \
			exit 1; \
		fi; \
	fi

# RAM-Limit für Bootstrap-Läufe: verhindert OOM-Kill der Shell bei Endlosschleifen.
ULIMIT_VM := ulimit -v $$(( 8 * 1024 * 1024 )) &&

# Aus Seed-Binary kompilieren (erster Bootstrap-Schritt)
build: lic_build_flags lic_secret
	$(ULIMIT_VM) $(SEED) $(SRC) -o lyxc

# #1726: `bootstrap` haengt von `lyxc` ab, aber es gab keine Regel dieses
# Namens — das Ziel war schlicht die gebaute Binary im Wurzelverzeichnis, und
# die ist git-ignoriert. In einem frischen Checkout oder Worktree endete
# `make bootstrap` deshalb mit "Keine Regel vorhanden, um das Ziel 'lyxc' zu
# erstellen", obwohl der Seed versioniert danebenliegt und genau dafuer da ist.
#
# Die Regel hat BEWUSST keine Voraussetzungen: so laeuft sie nur, wenn die
# Datei fehlt. Mit `lyxc: $(SEED)` wuerde make sie jedes Mal ueberschreiben,
# sobald der Seed neuer ist — also direkt nach jedem Verankern, und der
# gerade gebaute Compiler waere weg.
lyxc:
	@test -f $@ || { echo "  [kein ./lyxc — Seed $(SEED) wird uebernommen]"; cp $(SEED) $@; chmod +x $@; }

# Selbstkompilierung: lyxc kompiliert sich selbst (nimmt den Seed, wenn keins da ist)
bootstrap: lyxc lic_build_flags lic_secret
	$(ULIMIT_VM) ./lyxc $(SRC) -o lyxc.new
	mv lyxc.new lyxc

# Singularitätsprüfung: S3 (Seed→Quelle) == S4 (S3→Quelle)
# Hinweis: Der Seed kompiliert die große Quelle in bis zu 5 Versuchen
# (ASLR-bedingte non-deterministische Crashes bei großem Adressraum).
singularity: lic_build_flags lic_secret
	@echo "=== Singularitätsprüfung ==="
	@for i in 1 2 3 4 5; do \
		$(ULIMIT_VM) $(SEED) $(SRC) -o /tmp/lyxc_s3 2>/dev/null && break; \
		echo "  [S3-Versuch $$i fehlgeschlagen, retry...]"; \
	done; test -f /tmp/lyxc_s3
	@for i in 1 2 3 4 5; do \
		$(ULIMIT_VM) /tmp/lyxc_s3 $(SRC) -o /tmp/lyxc_s4 2>/dev/null && break; \
		echo "  [S4-Versuch $$i fehlgeschlagen, retry...]"; \
	done; test -f /tmp/lyxc_s4
	@sha256sum /tmp/lyxc_s3 /tmp/lyxc_s4
	@diff /tmp/lyxc_s3 /tmp/lyxc_s4 \
		&& echo "SINGULAR: S3 == S4" \
		|| (echo "NICHT SINGULAR: S3 != S4" && exit 1)
	@rm -f /tmp/lyxc_s3 /tmp/lyxc_s4

# ── Tests ─────────────────────────────────────────────────────────────────────

test: lyxc
	@echo "=== Integrationstest ==="
	./lyxc examples/basics/hello.lyx -o /tmp/lyxc_hello_test
	@/tmp/lyxc_hello_test
	@rm -f /tmp/lyxc_hello_test
	@echo "--- LX-25: Block Header ---"
	./lyxc tests/lx25_block_header_test.lyx -o /tmp/lyxc_lx25_test
	@/tmp/lyxc_lx25_test
	@rm -f /tmp/lyxc_lx25_test
	@echo "--- LX-26: Genesis Serializer ---"
	./lyxc tests/lx26_genesis_test.lyx -o /tmp/lyxc_lx26_test
	@/tmp/lyxc_lx26_test
	@rm -f /tmp/lyxc_lx26_test
	@echo "--- LX-27: TLV-Framework ---"
	./lyxc tests/lx27_tlv_test.lyx -o /tmp/lyxc_lx27_test
	@/tmp/lyxc_lx27_test
	@rm -f /tmp/lyxc_lx27_test
	@echo "--- LX-28: Section Block Emitter ---"
	./lyxc tests/lx28_sections_test.lyx -o /tmp/lyxc_lx28_test
	@/tmp/lyxc_lx28_test
	@rm -f /tmp/lyxc_lx28_test
	@echo "--- LX-29: Supply Chain Security ---"
	./lyxc tests/lx29_security_test.lyx -o /tmp/lyxc_lx29_test
	@/tmp/lyxc_lx29_test
	@rm -f /tmp/lyxc_lx29_test
	@echo "--- LX-30: LBF-Nativ Backend ---"
	./lyxc tests/lx30_lbf_backend_test.lyx -o /tmp/lyxc_lx30_test
	@/tmp/lyxc_lx30_test
	@rm -f /tmp/lyxc_lx30_test
	@echo "--- LX-31: lbf_loader ---"
	./lyxc tests/lx31_lbf_loader_test.lyx -o /tmp/lyxc_lx31_test
	@/tmp/lyxc_lx31_test
	@rm -f /tmp/lyxc_lx31_test
	./lyxc tests/lx32_lbf_import_test.lyx -o /tmp/lyxc_lx32_test
	@/tmp/lyxc_lx32_test
	@rm -f /tmp/lyxc_lx32_test
	./lyxc tests/lx33_dep_resolver_test.lyx -o /tmp/lyxc_lx33_test
	@/tmp/lyxc_lx33_test
	@rm -f /tmp/lyxc_lx33_test
	./lyxc tests/lx35_lbf_dump_test.lyx -o /tmp/lyxc_lx35_test
	@/tmp/lyxc_lx35_test
	@rm -f /tmp/lyxc_lx35_test
	@echo "--- LBF nativer Loader/Runtime (End-to-End) ---"
	./lyxc tests/lbf_run_test.lyx -o /tmp/lyxc_lbfrun_test
	@/tmp/lyxc_lbfrun_test
	@rm -f /tmp/lyxc_lbfrun_test
	@echo "--- LX-30: nativer lyxos-LYX!-Emit ---"
	@bash tests/lbf_native_emit_test.sh
	@echo "OK"
	@echo "--- LYXOS-WP-1: Arithmetik/Vergleiche (6 tests) ---"
	@bash tests/lyxos_wp1_arith_test.sh
	@echo "OK"
	@echo "--- LYXOS-WP-2: Control-Flow nativ ausgeführt (6 tests) ---"
	@bash tests/lyxos_wp2_controlflow_test.sh
	@echo "OK"
	@echo "--- LYXOS-WP-3: Globals nativ ausgeführt (5 tests) ---"
	@bash tests/lyxos_wp3_globals_test.sh
	@echo "OK"
	@echo "--- LYXOS-WP-4: Fields/Index Emission (4 tests) ---"
	@bash tests/lyxos_wp4_fields_test.sh
	@echo "OK"
	@echo "--- LYXOS-WP-5: Multi-Section-Metadaten (5 tests) ---"
	@bash tests/lyxos_wp5_sections_test.sh
	@echo "OK"
	@echo "--- LYXOS pchar-Variable an PrintStr (4 tests) ---"
	@bash tests/lyxos_pchar_var_test.sh
	@echo "OK"
	@echo "--- LYXOS user-Funktions-Calls (8 tests) ---"
	@bash tests/lyxos_call_args_test.sh
	@echo "OK"
	@echo "--- LYXOS Memory-Intrinsics peek/poke/StrCharAt (10 tests) ---"
	@bash tests/lyxos_builtin_intrinsics_test.sh
	@echo "OK"
	@echo "--- LYXOS strength-reduction *2^k / div2^k (20 tests) ---"
	@bash tests/lyxos_strength_reduction_test.sh
	@echo "OK"
	@echo "--- Statischer Methodenaufruf TypeName.Method() (7 tests) ---"
	@bash tests/static_method_call_test.sh
	@echo "OK"
	@echo "--- sys_open/sys_lseek Datei-Roundtrip (6 Prüfungen) ---"
	./lyxc --std-path=. tests/sys_file_syscalls_test.lyx -o /tmp/lyxc_sf_test
	@/tmp/lyxc_sf_test > /dev/null
	@rm -f /tmp/lyxc_sf_test
	@echo "OK"
	@echo "--- Select/Poll I/O-Multiplexing (3 Prüfungen) ---"
	./lyxc --std-path=. tests/select_poll_test.lyx -o /tmp/lyxc_sp_test
	@/tmp/lyxc_sp_test > /dev/null
	@rm -f /tmp/lyxc_sp_test
	@echo "OK"
	@echo "--- _indirect_call_N Argumentlage (5 Prüfungen) ---"
	./lyxc --std-path=. tests/indirect_call_test.lyx -o /tmp/lyxc_ic_test
	@/tmp/lyxc_ic_test > /dev/null
	@rm -f /tmp/lyxc_ic_test
	@echo "OK"
	@echo "--- Keine Phantom-Builtins in sema (10 tests) ---"
	@bash tests/no_phantom_builtins_test.sh
	@echo "OK"
	@echo "--- Import auf fehlendes Modul (6 tests) ---"
	@bash tests/dangling_import_test.sh
	@echo "OK"
	@echo "--- Mehrdeutige Symbole aus zwei Units (4 Prüfungen) ---"
	@bash tests/ambiguous_symbol_test.sh
	@echo "OK"
	@echo "--- Printf im x86-Codegen (15 Prüfungen) ---"
	@bash tests/printf_x86_test.sh
	@echo "OK"
	@echo "--- uintN als Schreibweise von uN (6 Prüfungen) ---"
	@bash tests/uint_alias_test.sh
	@echo "OK"
	@echo "--- zstd: melden statt raten (3 Prüfungen) ---"
	@bash tests/zstd_fail_closed_test.sh
	@bash tests/zstd_compress_test.sh
	@bash tests/gzip_test.sh
	@bash tests/deflate_single_source_test.sh
	@bash tests/brotli_compress_test.sh
	@bash tests/brotli_decode_test.sh
	@bash tests/match_guard_test.sh
	@bash tests/range_type_test.sh
	@bash tests/storage_class_test.sh
	@bash tests/struct_layout_test.sh
	@bash tests/struct_ausrichtung_test.sh
	@bash tests/stdlib_umwandlung_test.sh
	@bash tests/stdlib_z3_test.sh
	@bash tests/cli_schalter_z6_test.sh
	@bash tests/cli_schalter_z13_test.sh
	@bash tests/sema_unitgrenzen_z14_test.sh
	@bash tests/oop_vererbung_test.sh
	@bash tests/bibliotheken_runde3_test.sh
	@bash tests/klassen_runde4_test.sh
	@bash tests/datetime_runde5_test.sh
	@bash tests/ffi_abi_runde6_test.sh
	@bash tests/struct_arrays_runde8_test.sh
	@bash tests/sema_runde9_test.sh
	@bash tests/klassenarray_1646_test.sh
	@bash tests/laute_abbrueche_runde10_test.sh
	@bash tests/krypto_runde11_test.sh
	@bash tests/stille_fehlfunktion_runde12_test.sh
	@bash tests/aufloesung_runde13_test.sh
	@bash tests/stdlib_runde14_test.sh
	@bash tests/vorwaerts_subnormal_runde15_test.sh
	@bash tests/stille_varianten_runde16_test.sh
	@bash tests/classname_test.sh
	@bash tests/win64_pe_test.sh
	@bash tests/win64_dll_namen_test.sh
	@bash tests/doppelte_mitglieder_test.sh
	@bash tests/schluesselwoerter_test.sh
	@bash tests/struct_rueckgabe_test.sh
	@bash tests/rueckgabetyp_test.sh
	@bash tests/override_unitgrenze_test.sh
	@bash tests/sret_argumentgrenze_test.sh
	@bash tests/vmt_struct_rueckgabe_test.sh
	@bash tests/lyxos_runde_test.sh
	@bash tests/lyxos_builtin_ids_test.sh
	@bash tests/lyxos_stdlib_import_test.sh
	@bash tests/ir_importpfad_test.sh
	@bash tests/fnptr_modulvar_test.sh
	@bash tests/builtin_drift_test.sh
	@bash tests/gleitkomma_builtins_test.sh
	@bash tests/blockb_builtins_test.sh
	@bash tests/erreichbarkeit_test.sh
	@bash tests/lyxos_posix_syscalls_test.sh
	@bash tests/lyxos_nummernraum_test.sh
	@echo "--- #2626: std.time auf lyxos, beide Bauwege am Erzeugnis ---"
	@bash tests/lyxos_std_time_2626_test.sh
	@bash tests/lyxos_syscall_ist_test.sh
	@echo "--- #2121: wasm32-Ziel, Differenztest gegen x86-64 unter Node ---"
	@bash tests/wasm32_2121_test.sh
	@echo "--- #2121: Abnahme des Melders -- Vektordateien unter Node/Chrome/Firefox, Konstantzeit ---"
	@bash tests/wasm32_vektoren_2121_test.sh
	@bash tests/lyxos_alloc_groesse_test.sh
	@bash tests/asm_listing_datei_test.sh
	@bash tests/feld_endian_test.sh
	@bash tests/crt_raw_test.sh
	@bash tests/lyxvision_keyevent_2713_test.sh
	@bash tests/lyxvision_maus_2714_test.sh
	@bash tests/lyxvision_eofschleife_2715_test.sh
	@bash tests/lyxvision_verteilstelle_2716_test.sh
	@bash tests/lyxvision_rahmen_2717_2722_test.sh
	@bash tests/lyxvision_api_2718_2721_test.sh
	@bash tests/lyxvision_treiber_2736_2738_test.sh
	@bash tests/lyxvision_widgetdaten_2741_2742_test.sh
	@bash tests/lyxvision_zellpuffer_2746_test.sh
	@bash tests/lyxvision_flaeche_2733_2734_test.sh
	@bash tests/lyxvision_layout_2735_test.sh
	@bash tests/lyxvision_applayout_2754_test.sh
	@bash tests/lyxvision_fensterzeichnen_2758_2759_test.sh
	@bash tests/lyxvision_menue_2762_2763_2764_test.sh
	@bash tests/capability_io_tty_test.sh
	@bash tests/capability_signalfd_test.sh
	@bash tests/seccomp_sendto_test.sh
	@bash tests/typidentitaet_test.sh
	@bash tests/capability_runde_b_test.sh
	@bash tests/lcbs_abdeckung_test.sh
	@bash tests/lyxos_zeit_builtins_test.sh
	@bash tests/con_globals_test.sh
	@bash tests/lyxos_argv_test.sh
	@bash tests/lyxos_caps_geraete_test.sh
	@echo "--- rmdir/unlink auf die flache sys_unlink-Form (#2531) ---"
	@bash tests/lyxos_unlink_dir_test.sh
	@echo "--- Hintergrunddienste und Graph-Stelligkeit (#2544, #2529) ---"
	@bash tests/lyxos_dienste_2544_test.sh
	@bash tests/lyu_arch_lyxos_2536_test.sh
	@bash tests/lyu_ir_varint_2538_test.sh
	@bash tests/lyu_dim_utype_2514_test.sh
	@bash tests/lyu_con_verweis_2566_test.sh
	@echo "--- Interface aus .lyu bleibt Interface (#2604) ---"
	@bash tests/iface_lyu_2604_test.sh
	@bash tests/gc_functions_2551_test.sh
	@bash tests/laute_fehler_tanz1_test.sh
	@bash tests/paket_lyu_frisch_2557_test.sh
	@bash tests/tanz3_abi_scrub_test.sh
	@bash tests/lyxos_caps_warnung_test.sh
	@bash tests/ir_if_kette_test.sh
	@echo "--- match und switch auf dem IR-Weg (#1825) ---"
	@bash tests/ir_match_test.sh
	@echo "--- lokale Strukturen auf dem IR-Weg (#1835) ---"
	@bash tests/ir_struct_test.sh
	@echo "--- inline liegende Aggregatfelder auf dem IR-Weg (#2542) ---"
	@bash tests/ir_inline_feld_test.sh
	@echo "--- Wert-Struct-Felder und dritte Vererbungsstufe auf dem IR-Weg (#2611, #2628) ---"
	@bash tests/ir_struct_feld_dispatch_test.sh
	@echo "--- Schreibweisen, die es nicht gibt (#1819) ---"
	@bash tests/verrottete_syntax_test.sh
	@echo "--- Attribute vor einer Funktion (#1254) ---"
	@bash tests/attribut_an_funktion_test.sh
	@echo "--- Knotenindex importierter Symbole (#1857) ---"
	@bash tests/importierte_symbole_test.sh
	@echo "--- Projektdatei *.lpf ---"
	@bash tests/lpf_projekt_test.sh
	@echo "--- MemSet auf dem IR-Weg (#1842) ---"
	@bash tests/memset_ir_test.sh
	@echo "--- super.Methode() auf dem IR-Weg (#1841) ---"
	@bash tests/super_ir_test.sh
	@echo "--- Kosten des Importgraphen (#1845) ---"
	@bash tests/import_graph_test.sh
	@echo "--- new liefert genullten Speicher (#1848) ---"
	@bash tests/new_nullung_test.sh
	@echo "--- `new` belegt die Objektgroesse, nicht eine Seite (#1836) ---"
	@bash tests/new_speicher_test.sh
	@echo "--- Disassemblat: Befehlsgrenzen gegen objdump (#1370) ---"
	@bash tests/disasm_test.sh
	@bash tests/iso_verzeichnisse_test.sh
	@bash tests/win64_syscalls_test.sh
	@bash tests/win64_syscall_abweisen_2519_test.sh
	@echo "--- win64: Datei-API ueber Win32 statt roher Syscalls (#2461) ---"
	@bash tests/win64_datei_api_test.sh
	@echo "--- win64: FFI ab dem fuenften Argument (#2467) ---"
	@bash tests/win64_ffi_viele_argumente_test.sh
	@echo "--- IR-Weg: mulhi/umulhi (#2460) ---"
	@bash tests/ir_mulhi_test.sh
	@echo "--- IR-Weg: Feld eines importierten Typs (#2459) ---"
	@bash tests/ir_feld_importierter_typ_test.sh
	@bash tests/ir_argslots_test.sh
	@bash tests/include_pfade_test.sh
	@bash tests/weiche_schluesselwoerter_test.sh
	@bash tests/profile_schalter_test.sh
	@bash tests/doku_zusagen_test.sh
	@bash tests/capability_legacy_test.sh
	@bash tests/ci_ziele_test.sh
	@bash tests/schreibfehler_test.sh
	@bash tests/svg_ausgabe_test.sh
	@bash tests/stdlib_z20_test.sh
	@bash tests/sprache_z16_test.sh
	@bash tests/codegen_ausdruecke_test.sh
	@bash tests/stdlib_mathe_test.sh
	@bash tests/ir_builtins_test.sh
	@echo "--- riscv: Erzeugnisse ausfuehren, nicht nur uebersetzen (#1740) ---"
	@bash tests/riscv_laufzeit_test.sh
	@echo "--- Klassen auf den IR-Zielen ausfuehren (#1767) ---"
	@bash tests/oop_laufzeit_test.sh
	@echo "--- arm64: Erzeugnisse ausfuehren, nicht nur uebersetzen (#1769) ---"
	@bash tests/arm64_laufzeit_test.sh
	@bash tests/abstrakter_aufruf_2728_test.sh
	@echo "--- Ausgabe-Strings bleiben ASCII (#2475) ---"
	@bash tests/ausgabe_ascii_2475_test.sh
	@echo "--- zielgebundene Builtins nennen die Ursache, Liste weder zu weit noch zu eng (#2427) ---"
	@bash tests/nurlyxos_2427_test.sh
	@bash tests/shani_lyxos_2438_test.sh
	@bash tests/lyxos_syscallnamen_2522_test.sh
	@echo "--- fs-Builtins wirken auf x86, arm64 und riscv; mkdir-Modus 0755 (#2463, #2465) ---"
	@bash tests/zielmatrix_2463_test.sh
	@echo "--- ClassName() liefert auf allen Zielen denselben Namen (#2426) ---"
	@bash tests/classname_2426_test.sh
	@echo "--- rmdir entfernt auf arm64 und riscv wirklich (#2450) ---"
	@bash tests/rmdir_2450_test.sh
	@echo "--- parallel Array<f32>: Werte auf x86-64 UND arm64 (#2183, #2184, #2185) ---"
	@bash tests/simd_f32_test.sh
	@echo "--- --std-path ist autoritativ, kein stiller Rueckfall (#2201) ---"
	@bash tests/std_path_autoritativ_test.sh
	@echo "--- std.cpu.features gegen die echte CPU, beide Richtungen (#2187) ---"
	@bash tests/cpu_features_test.sh
	@echo "--- std.cpu: Statusmodell, Identitaet, Topologie, Caches (#2397) ---"
	@bash tests/cpu_describe_2397_test.sh
	@echo "--- std.cpu: Begruendung der Nutzbarkeit, beide Richtungen (#2398) ---"
	@bash tests/cpu_reason_2398_test.sh
	@echo "--- std.cpu: Prozessgrenzen in drei Laeufen (#2399) ---"
	@bash tests/cpu_limits_2399_test.sh
	@echo "--- std.cpu: Governor, Boost, vier getrennte Taktfelder (#2400) ---"
	@bash tests/cpu_power_2400_test.sh
	@echo "--- std.cpu: gemessener Takt gegen perf stat (#2401) ---"
	@bash tests/cpu_clock_2401_test.sh
	@echo "--- lyx-cpu: CLI gegen lscpu/sysfs/perf, JSON gegen Parser (#2402) ---"
	@bash tests/lyx_cpu_cli_2402_test.sh
	@echo "--- vorzeichenlose Division durch konstanten Divisor ohne div (#2333) ---"
	@bash tests/div_magie_unsig_2333_test.sh
	@echo "--- Merktabelle fuer die Methodendeklaration, Schluessel (#2321) ---"
	@bash tests/methodmerker_2321_test.sh
	@echo "--- std.url: Getter liefern Bestandteile, nicht den Rest (#2366) ---"
	@bash tests/url_getter_2366_test.sh
	@echo "--- TCP-Zeitlimits: Wirkung und Gegenrichtung (#2294) ---"
	@bash tests/tcp_timeout_2294_test.sh
	@echo "--- AES-NI: FIPS-197-Vektoren, beide Wege gleich, Bytemuster (#2383) ---"
	@bash tests/aes_ni_test.sh
	@echo "--- GHASH mit PCLMULQDQ, AES-NI in AES-GCM, beide Wege gleich (#2390) ---"
	@bash tests/ghash_pclmul_2390_test.sh
	@echo "--- MD4 (RFC 1320) und NT-Hash, mit Gegenprobe (#2638) ---"
	@bash tests/md4_2638_test.sh
	@echo "--- HMAC ueber MD4/MD5/SHA-1/SHA-2, RFC 2202 und 4231 (#2638) ---"
	@bash tests/hmac_generisch_2638_test.sh
	@echo "--- AES-CMAC (RFC 4493) und SP-800-108-Ableitung, beide Wege gleich (#2638) ---"
	@bash tests/aes_cmac_2638_test.sh
	@echo "--- AES-CCM (RFC 3610), alle 12 Pakete, jedes Bit gekippt (#2638) ---"
	@bash tests/aes_ccm_2638_test.sh
	@echo "--- SHA-NI-Schnellweg fuer SHA-256, beide Wege gleich (#2391) ---"
	@bash tests/sha_ni_2391_test.sh
	@echo "--- fma mit einer Rundung, Hardware und exakter Rueckfall gegen libm (#2403) ---"
	@bash tests/fma_2403_test.sh
	@echo "--- memcpy: jedes Byte und Waechter, alle Wegegrenzen des Helfers (#2353) ---"
	@bash tests/memcpy_2353_test.sh
	@echo "--- RDRAND/RDSEED als Zusatz-Entropie, Erfolg statt Wert (#2392) ---"
	@bash tests/rand_hw_2392_test.sh
	@echo "--- Vektorarena: kein Wachstum, kein Syscall je Operation (#2206) ---"
	@bash tests/vektorarena_test.sh
	@echo "--- VEX-Encoder: Kodierungen zurueckgelesen (#2192, Schnitt 1) ---"
	@bash tests/vex_encoder_test.sh
	@echo "--- Vektorablage: Zuweisung rechnet in die vorhandene (#2213) ---"
	@bash tests/vektorablage_wieder_test.sh
	@echo "--- SIMD-Elementbreite: f64 echt, Ganzzahl abgewiesen (#2199) ---"
	@bash tests/simd_elembreite_test.sh
	@echo "--- AVX2-Vektorpfad: Werte, Waechter, Erzeugnis beidseitig (#2205) ---"
	@bash tests/avx2_vektorpfad_test.sh
	@echo "--- f64-Parameter: ganzzahliges Literal wandeln, drei Ziele (#2219) ---"
	@bash tests/f64_argument_test.sh
	@echo "--- IntToStr aus der Bump-Arena: kein mmap je Aufruf (#2225) ---"
	@bash tests/inttostr_2225_test.sh
	@echo "--- HashMap: Duplikat nach Del, keyLen-Hash, Speicher (#2226) ---"
	@bash tests/hashmap_2226_test.sh
	@echo "--- Einbettung kleiner Funktionen, beide Richtungen (#2208) ---"
	@bash tests/einbettung_test.sh
	@echo "--- StrCharAt als ein Befehl, Weg beidseitig (#2228) ---"
	@bash tests/strcharat_direkt_test.sh
	@echo "--- std-Schleifen: Werte gegen Referenzen, StrCount linear (#2228) ---"
	@bash tests/std_laufzeit_2228_test.sh
	@echo "--- Methoden-Einbettung: Werte und Weg beidseitig (#2228) ---"
	@bash tests/methoden_einbettung_test.sh
	@echo "--- Hintere Argumente direkt ins Register (#2228) ---"
	@bash tests/direkte_argumente_test.sh
	@echo "--- rotl32/rotr32: Werte auf drei Zielen, Weg auf x86 (#2177) ---"
	@bash tests/rotl32_2177_test.sh
	@echo "--- xxHash32/64 gegen Referenzwerte (#2235) ---"
	@bash tests/xxhash_2235_test.sh
	@echo "--- bench/arr_int: Ganzzahl-Feldkerne wie C, drei Ziele (#2195) ---"
	@bash tests/bench_arr_int_test.sh
	@echo "--- Compilatprofil: Datenvertrag, Fehlerpfade, Compilat bitgleich (#2343) ---"
	@bash tests/compile_profile_test.sh
	@echo "--- Zeichenketten-Builtins arm64/riscv aus dem Bump-Block (#2227) ---"
	@bash tests/bump_ir_2227_test.sh
	@echo "--- esp32/arm-cm: 64-Bit-Anfangswerte laut beim Lesen (#2239) ---"
	@bash tests/wort32_merker_2239_test.sh
	@echo "--- Negation eines parallel Array: Bitmuster, Mischformen laut (#2222) ---"
	@bash tests/simd_neg_2222_test.sh
	@echo "--- Bit-Builtins auf esp32 und arm-cm4: Werte, 64-Bit-Formen laut (#2228) ---"
	@bash tests/bit_builtins_alle_ziele_test.sh
	@echo "--- Registerkandidaten: je Deklaration, pchar, Objekte, self (#2228) ---"
	@bash tests/register_kandidaten_test.sh
	@echo "--- Zwischenwerte in Registern, Sprungpaare ausgerichtet (#2228) ---"
	@bash tests/ausdruck_register_test.sh
	@echo "--- Rechtsshift mit/ohne Vorzeichen auf allen Zielen (#2236) ---"
	@bash tests/rechtsshift_2236_test.sh
	@echo "--- kleine f64-Literale auf den IR-Zielen (#2223) ---"
	@bash tests/f64_kleine_literale_2223_test.sh
	@echo "--- nicht schreibbarer Ausgabepfad auf jedem Ziel (#2179) ---"
	@bash tests/ausgabepfad_ziele_2179_test.sh
	@echo "--- arm-cm: 64-Bit-Konstanten laut (#2237) ---"
	@bash tests/arm_cm_konstanten_2237_test.sh
	@echo "--- Bit-Builtins und ISA-Gating am Erzeugnis (#2190, #2191) ---"
	@bash tests/bit_builtins_test.sh
	@echo "--- Cortex-M: Abbild starten und ueber Semihosting ausgeben (#1744) ---"
	@bash tests/arm_cm_laufzeit_test.sh
	@echo "--- xtensa: Erzeugnisse ausfuehren (#1786) ---"
	@bash tests/xtensa_laufzeit_test.sh
	@bash tests/compile_unit_codegen_test.sh
	@bash tests/skalierung_z2b_test.sh
	@bash tests/lfd_grammatik_test.sh
	@bash tests/lfd_parser_test.sh
	@bash tests/ref_parameter_test.sh
	@bash tests/log_z4_test.sh
	@bash tests/systeminfo_uuid_z7_test.sh
	@bash tests/regex_z8_test.sh
	@bash tests/rect_color_z9_test.sh
	@bash tests/https_parser_z10_test.sh
	@bash tests/flight_crit_heap_test.sh
	@bash tests/flight_crit_transitiv_test.sh
	@bash tests/f64_typspur_import_test.sh
	@bash tests/sprachluecken_z5_test.sh
	@bash tests/type_inference_test.sh
	@bash tests/struct_method_test.sh
	@bash tests/named_args_test.sh
	@bash tests/tuple_test.sh
	@bash tests/default_param_test.sh
	@bash tests/static_member_test.sh
	@bash tests/oop_super_abstract_test.sh
	@bash tests/nullable_test.sh
	@bash tests/is_type_test.sh
	@bash tests/range_runtime_test.sh
	@bash tests/attribute_test.sh
	@echo "--- @integrity: Lockstep + Scrub-Sweep (#1878/#1877/#1879) ---"
	@bash tests/integrity_test.sh
	@echo "--- grant-Warnung meldet nur, wo sie etwas sagt (#1899) ---"
	@bash tests/grant_warnung_test.sh
	@echo "--- Runde F: ui.notify, @integrity an Unit und IR-Zielen (#1912/#1916/#1917) ---"
	@bash tests/runde_f_test.sh
	@echo "--- std.fs.fat: FAT12/16/32 lesen (94 Pruefungen gegen mkfs.vfat-Abbilder) ---"
	@bash tests/fat_test.sh
	@echo "--- std.fs.exfat: exFAT lesen (42 Pruefungen, Vorlage von fsck.exfat bestaetigt) ---"
	@bash tests/exfat_test.sh
	@echo "--- std.fs.ext4: ext2/3/4 lesen (53 Pruefungen, Vorlage von e2fsck bestaetigt) ---"
	@bash tests/ext4_test.sh
	@echo "--- std.fs.ntfs: NTFS lesen (33 Pruefungen, gegen ntfsls abgeglichen) ---"
	@bash tests/ntfs_test.sh
	@echo "--- std.fs.squashfs: SquashFS 4.0 lesen (37 Pruefungen, gegen unsquashfs) ---"
	@bash tests/squashfs_test.sh
	@echo "--- std.fs.part: MBR und GPT (47 Pruefungen, Kette bis ins Dateisystem) ---"
	@bash tests/part_test.sh
	@echo "--- Geraeteliste: Eintraege existieren und sind begruendet (#1937) ---"
	@bash tests/geraet_liste_test.sh
	@echo "--- std.audio.alsa: Fehlerkonvention und Formatwahl (#1930) ---"
	@bash tests/alsa_format_test.sh
	@echo "--- #2451: der IR-Import nimmt nur das Benutzte ---"
	@bash tests/dce_ir_import_test.sh
	@echo "--- #2706: geerbtes Feld mit importiertem Klassentyp auf den IR-Zielen ---"
	@bash tests/ir_geerbtes_feld_importiert_2706_test.sh
	@echo "--- #2441: std.audio + std.fs gemeinsam importierbar ---"
	@bash tests/audio_fs_symbolkollision_test.sh
	@echo "--- #2444: jede Unit hat ein .lyu im Paketbaum ---"
	@bash tests/paket_lyu_vollstaendig_test.sh
	@echo "--- #2445: unbrauchbare .lyu nennt die Datei ---"
	@bash tests/lyu_leser_laut_test.sh
	@echo "--- #2446: .lyu ist reproduzierbar und ortsunabhaengig ---"
	@bash tests/lyu_reproduzierbar_test.sh
	@echo "--- #2622: eine Quellaenderung zieht die importierenden .lyu nach ---"
	@bash tests/unit_deps_2622_test.sh
	@echo "--- #2633: lokal gebauter Unit-Baum ueberlebt das Hochruesten ---"
	@bash tests/paket_units_erhalt_2633_test.sh
	@echo "--- #2642: jeder eingecheckte Unit-Baum steht in LYU_BAEUME ---"
	@bash tests/unit_baum_gelistet_2642_test.sh
	@echo "--- #2448: LPM-Paket std ---"
	@bash tests/lpm_std_paket_test.sh
	@echo "--- std.aero: Atmosphaere, Flugleistung, Vorhersage, Profile, Warteschleifen ---"
	@bash tests/aero_test.sh
	@bash tests/ee_test.sh
	@bash tests/coordinates_test.sh
	@bash tests/geodesy_test.sh
	@echo "--- std.zlib: entpacken schreibt nie ueber den Puffer (#1951) ---"
	@bash tests/zlib_schranke_test.sh
	@echo "--- Fehlgeschlagene Speicheranforderung meldet (#1947) ---"
	@bash tests/mmap_geprueft_test.sh
	@echo "--- Kurzsprung darf nicht still ueberlaufen (#1915) ---"
	@bash tests/kurzsprung_test.sh
	@bash tests/while_limit_test.sh
	@bash tests/grammar_gaps_test.sh
	@echo "OK"
	@echo "--- Verschachtelte Funktionen (8 Prüfungen) ---"
	./lyxc --std-path=std tests/nested_fn_test.lyx -o /tmp/lyxc_nfn_test
	@/tmp/lyxc_nfn_test > /dev/null
	@rm -f /tmp/lyxc_nfn_test
	@echo "OK"
	@echo "--- Verschachtelte Funktionen: Capture-Grenze (7 tests) ---"
	@bash tests/nested_fn_capture_test.sh
	@echo "OK"
	@echo "--- Methodenaufruf auf Aufruf-Ergebnis (13 Prüfungen) ---"
	./lyxc --std-path=std tests/method_result_dispatch_test.lyx -o /tmp/lyxc_mrd_test
	@/tmp/lyxc_mrd_test > /dev/null
	@rm -f /tmp/lyxc_mrd_test
	@echo "OK"
	@echo "--- Verschachtelte Aufrufe mit Stack-Argumenten (11 Prüfungen) ---"
	./lyxc --std-path=std tests/nested_call_stackargs_test.lyx -o /tmp/lyxc_ncs_test
	@/tmp/lyxc_ncs_test > /dev/null
	@rm -f /tmp/lyxc_ncs_test
	@echo "OK"
	@echo "--- Statischer Methodenaufruf: Codegen/Argumentlage (10 Prüfungen) ---"
	./lyxc --std-path=std tests/static_method_codegen_test.lyx -o /tmp/lyxc_smc_test
	@/tmp/lyxc_smc_test > /dev/null
	@rm -f /tmp/lyxc_smc_test
	@echo "OK"
	@echo "--- std.process gegen echte Prozesse (8 Prüfungen) ---"
	./lyxc --std-path=std tests/process_unit_test.lyx -o /tmp/lyxc_process_test
	@/tmp/lyxc_process_test > /dev/null
	@rm -f /tmp/lyxc_process_test
	@echo "OK"
	@echo "--- FFI-Trust-Grenze von --compile-unit (7 tests) ---"
	@bash tests/ffi_unit_trust_test.sh
	@echo "OK"
	@echo "--- FFI-Vertrauen beim Import nach Herkunft (#2202) ---"
	@bash tests/ffi_herkunft_2202_test.sh
	@echo "--- --profile laesst Argumentregister in Ruhe (#2180) ---"
	@bash tests/profile_argumente_2180_test.sh
	@echo "--- --profile: Bericht nach Gesamttakten sortiert (#2259) ---"
	@bash tests/profile_sortierung_2259_test.sh
	@echo "--- --profile: Rekursion inklusive, keine 0-calls-Zeilen (#2249) ---"
	@bash tests/profile_rekursion_2249_test.sh
	@echo "--- IR-Ziele: Array-Kopf wie x86, Struct-Elemente, lseek (#2262, #2260) ---"
	@bash tests/ir_array_kopf_2262_test.sh
	@echo "--- IR-Ziele: Selbstbau-Builtins, logisches Nicht, Selbstbau arm64/riscv (#2266, #2271) ---"
	@bash tests/ir_selbstbau_2266_test.sh
	@bash tests/getrandom_ir_2651_test.sh
	@echo "--- #2655: Vergleich mit as uint64 ist auf jedem Ziel vorzeichenlos ---"
	@bash tests/ir_uint64_vergleich_2655_test.sh
	@echo "--- getpid auf allen IR-Zielen, Wert gegen die Shell gepruefen (#2343) ---"
	@bash tests/getpid_backends_test.sh
	@echo "--- Builtin-IDs ohne Doppelbelegung, Float-Speicher auf allen Zielen (#2265) ---"
	@bash tests/builtin_kollision_2265_test.sh
	@echo "--- IR-Ziele: FileSize aus Bausteinen, ArgvGet als Text (#2258, #2274) ---"
	@bash tests/filesize_argvget_ir_2258_2274_test.sh
	@echo "--- Ganzzahlkonstanten gleich auf allen Zielen, riscv LUI+ADDI (#2292) ---"
	@bash tests/riscv_konstanten_2292_test.sh
	@echo "--- && und || werten bedingt aus, auf allen Zielen (#2276) ---"
	@bash tests/kurzschluss_2276_test.sh
	@echo "--- f64-Typherleitung ohne Typangabe (peekf64) auf allen Zielen (#2287) ---"
	@bash tests/f64_typherleitung_2287_test.sh
	@echo "--- Canary nur bei Rahmenpuffer, Ueberlauf loest weiter aus (#2245) ---"
	@bash tests/canary_rahmenpuffer_2245_test.sh
	@echo "--- StrNew belegt aus der Arena, Puffer bleibt genullt (#2296) ---"
	@bash tests/strnew_arena_2296_test.sh
	@echo "--- eine Unit wird einmal gelesen und geparst (#2176) ---"
	@bash tests/parse_cache_2176_test.sh
	@bash tests/autovektor_2194_test.sh
	@bash tests/vektor_hilfsindex_2334_test.sh
	@bash tests/vektor_schranke_literal_2350_test.sh
	@bash tests/vektor_schranke_feld_2350_test.sh
	@bash tests/strlen_schleifen_2352_test.sh
	@bash tests/strsafecharat_url_2364_test.sh
	@bash tests/strsafecharat_regex_2364_test.sh
	@bash tests/strlen_je_aufruf_2369_test.sh
	@bash tests/vektor_gruende_2363_test.sh
	@bash tests/vektor_ausrichtung_2372_test.sh
	@bash tests/vektor_basis_ausdruck_2363_test.sh
	@bash tests/vektor_kopierschleife_2375_test.sh
	@bash tests/vektor_zeigerbasis_2363_test.sh
	@bash tests/vektor_feldbasis_2378_test.sh
	@bash tests/voidwert_leser_2326_test.sh
	@bash tests/ablage_alle_zweige_2349_test.sh
	@bash tests/vektor_reduktion_2335_test.sh
	@bash tests/vektor_int8mul_2336_test.sh
	@bash tests/rumpfausrichtung_2339_test.sh
	@echo "--- Suchschleifen vorspulen: Wert, Erzeugnis, Gegenrichtung (#2360) ---"
	@bash tests/vektor_suche_2360_test.sh
	@echo "--- SemaRTI: Ablauf, Capability-Durchsetzung, Uebersetzerseite ---"
	@bash tests/semarti_mvp_test.sh
	@echo "--- SemaRTI: @operation am Code, erzeugte Unit, Formpruefung (#2419) ---"
	@bash tests/semarti_attribut_test.sh
	@echo "--- Struct-Zuweisung an eine Modulvariable kopiert den Inhalt (#2421) ---"
	@bash tests/record_2421_test.sh
	@bash tests/code_offset_2339_test.sh
	@bash tests/str_primitiven_simd_test.sh
	@bash tests/div_konstante_2330_test.sh
	@bash tests/div_magie_2330_test.sh
	@bash tests/locals_merker_2316_test.sh
	@echo "--- StrSplit zerlegt auf allen Zielen gleich (#2305) ---"
	@bash tests/strsplit_ir_2305_test.sh
	@echo "--- parallel Array traegt Ganzzahlen, auf x86/arm64/lyxos (#2247) ---"
	@bash tests/simd_ganzzahl_2247_test.sh
	@echo "--- peek8/16/32/64 bedeuten auf jedem Ziel dasselbe (#2300) ---"
	@bash tests/peek_breiten_2300_test.sh
	@echo "--- peek32 mit Maske 0xFFFFFFFF ist ein Ladebefehl (#2247) ---"
	@bash tests/peek32_vorzeichenlos_2247_test.sh
	@echo "--- Akkumulator rechnet unmittelbar im Register (#2247) ---"
	@bash tests/akkumulator_register_2247_test.sh
	@echo "--- Schleifenverwaltung: Inkrement und Vergleich auf dem Register (#2247) ---"
	@bash tests/schleifenverwaltung_2247_test.sh
	@echo "--- kommutative Operation: einfaches Local links als Operand (#2247) ---"
	@bash tests/binop_local_links_2247_test.sh
	@echo "--- for: Laufvariable blockweise, auf allen Zielen gleich (#2277) ---"
	@bash tests/for_laufvariable_2277_test.sh
	@echo "--- IR-Ziele: Slots wiederverwendet, Namen blockweise (#2270) ---"
	@bash tests/ir_slots_2270_test.sh
	@echo "--- keine Spruenge ueber 32-Byte-Grenzen (#2244) ---"
	@bash tests/sprung_ausrichtung_2244_test.sh
	@echo "--- Vektordaten auf 64 Byte, Vektorschleifen unten geprueft (#2215) ---"
	@bash tests/vektor_ausrichtung_2215_test.sh
	@echo "--- GLX-/EGL-Wrapper (4 tests) ---"
	@bash tests/glx_egl_wrappers_test.sh
	@echo "OK"
	@echo "--- unbekannte Feldnamen (4 tests) ---"
	@bash tests/unknown_field_test.sh
	@echo "OK"
	@echo "--- AST-Sentinel fuer Knotenindex -1 (3 tests) ---"
	@bash tests/node_sentinel_test.sh
	@echo "OK"
	@echo "--- Atomics und Mutex (11 tests) ---"
	@bash tests/atomics_test.sh
	@echo "OK"
	@echo "--- free-Arity: free(ptr, size) ueberall ---"
	@bash tests/free_arity_test.sh
	@echo "OK"
	@echo "--- Builtins, die Unit-Namen verdecken ---"
	@bash tests/builtin_shadow_test.sh
	@echo "OK"
	@echo "--- Testabdeckung: jede Datei einem Ziel zugeordnet ---"
	@bash tests/test_coverage_test.sh
	@bash tests/frischer_checkout_test.sh
	@bash tests/lyxc_umgebung_test.sh
	@bash tests/struct_param_ref_test.sh
	@bash tests/pruefziffern_test.sh
	@echo "OK"
	@echo "--- ebnf.md Keyword-Liste gegen den Compiler ---"
	@bash tests/ebnf_keywords_test.sh
	@echo "OK"
	@echo "--- Viertes Syscall-Argument liegt in r10 (5 Pruefungen) ---"
	@bash tests/syscall_r10_test.sh
	@echo "OK"
	@echo "--- seccomp-Filter deckt die emittierten Syscalls (12 Pruefungen) ---"
	@bash tests/seccomp_filter_test.sh
	@echo "OK"
	@echo "--- @stack_limit wird nachgewiesen (12 Pruefungen) ---"
	@bash tests/stack_limit_test.sh
	@echo "OK"
	@echo "--- @wcet wird nachgewiesen (30 Pruefungen) ---"
	@bash tests/wcet_test.sh
	@echo "OK"
	@echo "--- @flight_crit schaltet die FPU-Traps frei (15 Pruefungen) ---"
	@bash tests/flight_crit_test.sh
	@echo "OK"
	@echo "--- @redundant an Globals + --verify-tmr (17 Pruefungen) ---"
	@bash tests/verify_tmr_test.sh
	@echo "OK"
	@echo "--- Typen der binaeren Operatoren + Print (28 Pruefungen) ---"
	@bash tests/binop_types_test.sh
	@echo "OK"
	@echo "--- Map<K,V> als Sprachtyp (14 Pruefungen) ---"
	@bash tests/map_type_test.sh
	@echo "OK"
	@echo "--- panic ist nicht fangbar (10 Pruefungen) ---"
	@bash tests/panic_uncatchable_test.sh
	@echo "OK"
	@echo "--- finally beim vorzeitigen Verlassen des try (12 Pruefungen) ---"
	@bash tests/finally_exit_test.sh
	@echo "OK"
	@echo "--- catch bindet den geworfenen Wert (13 Pruefungen) ---"
	@bash tests/catch_binding_test.sh
	@echo "OK"
	@echo "--- 'self'/'super' als Parametername (12 Pruefungen) ---"
	@bash tests/self_param_test.sh
	@echo "OK"
	@echo "--- Linter meldet lesbar (14 Pruefungen) ---"
	@bash tests/lint_output_test.sh
	@echo "OK"
	@echo "--- Deklarationspruefungen: return, Doppelname (17 Pruefungen) ---"
	@bash tests/decl_checks_test.sh
	@echo "OK"
	@echo "--- Typpruefung bei Zuweisung, Rueckgabe, Argumenten (21 Pruefungen) ---"
	@bash tests/type_check_test.sh
	@echo "OK"
	@echo "--- Meldung bei zyklischem Import (13 Pruefungen) ---"
	@bash tests/import_cycle_message_test.sh
	@echo "OK"
	@echo "--- Interface-Dispatch (15 Pruefungen) ---"
	@bash tests/interface_dispatch_test.sh
	@echo "OK"
	@echo "--- Zuweisung an con wird abgewiesen (16 Pruefungen) ---"
	@bash tests/con_assignment_test.sh
	@echo "OK"
	@echo "--- Explizite Enum-Werte (16 Pruefungen) ---"
	@bash tests/enum_explicit_value_test.sh
	@echo "OK"
	@echo "--- x in a..b und for i in a..b (18 Pruefungen) ---"
	@bash tests/in_range_test.sh
	@echo "OK"
	@echo "--- NaN-Vergleiche folgen IEEE 754 (#1128) ---"
	@bash tests/nan_compare_test.sh
	@echo "OK"
	@echo "--- uint64-Vergleiche laufen unsigniert (#1126) ---"
	@bash tests/unsigned_compare_test.sh
	@echo "OK"
	@echo "--- f32 liefert den Wert statt des Bitmusters (#1127) ---"
	@bash tests/f32_value_test.sh
	@echo "OK"
	@echo "--- Rechtsshift auf int64 zieht das Vorzeichen nach (17 Pruefungen) ---"
	@bash tests/shift_right_signed_test.sh
	@echo "OK"
	@echo "--- @bounds_check(true) wirkt (12 Pruefungen) ---"
	@bash tests/bounds_check_directive_test.sh
	@echo "OK"
	@echo "--- Struct-Elemente in Tupeln (16 Pruefungen) ---"
	@bash tests/tuple_struct_elem_test.sh
	@echo "OK"
	@echo "--- Tupel-Rueckgabe aus Methoden (14 Pruefungen) ---"
	@bash tests/method_tuple_return_test.sh
	@echo "OK"
	@echo "--- Geerbte nicht-virtuelle Methode aufrufbar (14 Pruefungen) ---"
	@bash tests/inherited_method_call_test.sh
	@echo "--- Feld mit Klammern aufgerufen wird abgewiesen (#2429) ---"
	@bash tests/feld_mit_klammern_2429_test.sh
	@echo "OK"
	@echo "--- defer auf throw- und switch-break-Ausgang (16 Pruefungen) ---"
	@bash tests/defer_exit_paths_test.sh
	@echo "OK"
	@echo "--- Dynamisches Array ohne Initialisierung (12 Pruefungen) ---"
	@bash tests/dyn_array_decl_test.sh
	@echo "OK"
	@echo "--- Array als Funktionsparameter (12 Pruefungen) ---"
	@bash tests/array_param_test.sh
	@echo "OK"
	@echo "--- Bereichsmuster in match (12 Pruefungen) ---"
	@bash tests/match_range_test.sh
	@echo "OK"
	@echo "--- Einheitentypen: Faktor, Dimension, range/wraps (18 Pruefungen) ---"
	@bash tests/utype_test.sh
	@bash tests/units_test.sh
	@bash tests/std_unit_deklaration_test.sh
	@echo "--- std.list: ListStr* und ListInt64Exchange (14 Pruefungen) (#2485) ---"
	@bash tests/liststr_2485_test.sh
	@echo "--- .lyu: Typalias, f64-Konstante und pub var werden beschrieben (#2488) ---"
	@bash tests/lyu_dekl_2488_test.sh
	@echo "--- --emit=obj exportiert Funktions- und Methodensymbole (#2146 Stufe A) ---"
	@bash tests/obj_funktionssymbole_2146_test.sh
	@echo "--- die .lyu traegt das Objektabbild, architekturgebunden (#2146 Stufe B) ---"
	@bash tests/lyu_objabbild_2146_test.sh
	@echo "--- jede Helferreferenz geht durch eine Stelle (#2146 Stufe C, Vorarbeit) ---"
	@bash tests/helferref_eine_stelle_2146_test.sh
	@echo "--- das Abbild exportiert nur die eigenen Funktionen (#2146 Stufe C) ---"
	@bash tests/lyu_abbild_nur_eigene_2146_test.sh
	@echo "--- das Abbild ist auf den eigenen Code geschnitten und bindet (#2146 Stufe C2b) ---"
	@bash tests/lyu_abbild_schnitt_2146_test.sh
	@echo "--- globale Variablen binden ueber den Namen (#2146 Stufe C2c) ---"
	@bash tests/lyu_abbild_globale_2146_test.sh
	@echo "--- der eingebaute Binder bindet Abbilder aus der .lyu (#2146 Stufe C3) ---"
	@bash tests/lyu_binder_2146_test.sh
	@echo "--- Vorkompilate liegen je Architektur, der Kopf entscheidet (#2499) ---"
	@bash tests/arch_ablage_2499_test.sh
	@echo "--- das Paket traegt sich selbst: Vorkompilate mit Objektabbild (#2499) ---"
	@bash tests/paket_tragfaehig_2499_test.sh
	@echo "--- extern fn steht in der .lyu, FFI-Aufrufe binden (#2502) ---"
	@bash tests/lyu_externfn_2502_test.sh
	@echo "--- Capability-Angabe, pchar-Cast-Konstante und fn-Typ in der .lyu (#2449) ---"
	@bash tests/lyu_dekl_2449_test.sh
	@echo "--- FFI-Aufrufstellen im Abbild nennen das richtige Symbol (#2505) ---"
	@bash tests/lyu_ffi_index_2505_test.sh
	@echo "--- der Paketbau laeuft und das Paket traegt sich selbst ---"
	@bash tests/paket_bau_2499_test.sh
	@echo "--- #2696: Paketpruefung sieht alten Vorkompilatinhalt ---"
	@bash tests/paket_lyu_inhalt_2696_test.sh
	@bash tests/lyu_baum_benutzung_2765_test.sh
	@bash tests/lyu_vmt_objcode_2766_test.sh
	@echo "--- die Unit-Herkunft steht je Backend in der Tabelle (#2472) ---"
	@bash tests/dist_units_ziel_2472_test.sh
	@echo "--- der Fehlerwortschatz ist Teil der Schnittstelle (#2509, #2515) ---"
	@bash tests/stdlib_fehlerwortschatz_2509_test.sh
	@echo "--- portables Warten, x86-Teil getrennt (#2511, #2512) ---"
	@bash tests/net_wait_portabel_2511_test.sh
	@echo "--- lyxos-Gestaltpruefung ist nicht mehr fail-open (#2482) ---"
	@bash tests/lyxos_argc_2482_test.sh
	@echo "--- #2609: sys_timeline_query hat die Gestalt des Kernels (4 Argumente) ---"
	@bash tests/lyxos_timeline_gestalt_2609_test.sh
	@echo "--- #2627: Ruecksprunge der lyxos-Handbloecke treffen Befehlsgrenzen ---"
	@bash tests/lyxos_rueckspruenge_2627_test.sh
	@echo "--- #2607: spaeter deklarierte Klasse mit extends ist vorwaerts aufloesbar ---"
	@bash tests/klasse_vorwaerts_extends_2607_test.sh
	@bash tests/zielbaum_fehlt_2634_test.sh
	@bash tests/tls_hosts_probe_2613_test.sh
	@bash tests/vaes_ctr_2393_test.sh
	@bash tests/evex_avx512_2404_test.sh
	@bash tests/simd_asm_2521_test.sh
	@bash tests/cpu_verteiler_2198_test.sh
	@bash tests/vektorarena_abwickel_2676_test.sh
	@echo "--- #2637: Print/PrintLn mit f64 auf allen Zielen, gleiche Ausgabe ---"
	@bash tests/print_f64_ir_2637_test.sh
	@echo "--- Kernelnummern kommen aus der erzeugten Tabelle an (#2549) ---"
	@bash tests/lyxos_gen_builtins_2549_test.sh
	@echo "--- Zeiger-Syscalls 407-410 einzeln am Erzeugnis (#2601) ---"
	@bash tests/lyxos_cursor_syscalls_2601_test.sh
	@echo "--- mmap-Fehlerwert auf LyxOS ist 0, nicht -1 (#2594) ---"
	@bash tests/lyxos_mmap_fehlerwert_2594_test.sh
	@echo "--- annehmender Horcher auf LyxOS ueber sys_accept (#2593) ---"
	@bash tests/lyxos_accept_2593_test.sh
	@echo "--- Socket-Block 1536-1545: Gestalt am Aufruf und an der Emission (#2589) ---"
	@bash tests/lyxos_socket_gestalt_2589_test.sh
	@echo "--- faltbarer Zweig wird nicht gesenkt, Gates bleiben scharf (#2513) ---"
	@bash tests/ir_faltbarer_zweig_2513_test.sh
	@echo "--- Herkunft ohne procfs: kein readlink fuer lyxos (#2524) ---"
	@bash tests/herkunft_ohne_procfs_2524_test.sh
	@bash tests/embed_test.sh
	@bash tests/lyu_import_test.sh
	@bash tests/lyu_arch_test.sh
	@bash tests/ir_const_print_test.sh
	@bash tests/strconcat_ir_test.sh
	@bash tests/ir_syscalls_test.sh
	@bash tests/lyxos_linux_ids_test.sh
	@bash tests/backend_abdeckung_test.sh
	@bash tests/nested_fn_ir_test.sh
	@bash tests/verschachtelte_namen_test.sh
	@bash tests/unit_private_namen_test.sh
	@bash tests/tupel_ir_test.sh
	@bash tests/zuweisungsziel_test.sh
	@bash tests/ir_store_idx_test.sh
	@bash tests/ir_rest_arm64_test.sh
	@bash tests/qemu_name_test.sh
	@bash tests/munmap_ir_test.sh
	@bash tests/dispose_destruktor_ir_test.sh
	@bash tests/ir_nachlauf_methoden_test.sh
	@bash tests/ir_rahmen_test.sh
	@bash tests/operator_overloading_ir_test.sh
	@bash tests/builtin_stelligkeit_test.sh
	@bash tests/x86_aufrufe_test.sh
	@bash tests/builtin_verdeckung_test.sh
	@bash tests/builtin_verdeckung_import_test.sh
	@bash tests/sha512_test.sh
	@bash tests/crypto_sha2_hkdf_test.sh
	@bash tests/crypto_bignum_test.sh
	@bash tests/crypto_rsa_test.sh
	@bash tests/crypto_rsa_crt_test.sh
	@bash tests/crypto_ed25519_test.sh
	@bash tests/crypto_aead_test.sh
	@bash tests/crypto_x509_test.sh
	@bash tests/crypto_x509_kette_test.sh
	@bash tests/crypto_kette_rsa_ed25519_test.sh
	@bash tests/x509_nameconstraints_test.sh
	@bash tests/tls13_handschlag_test.sh
	@echo "--- #2649: SNI im ClientHello, am Erzeugnis und gegen OpenSSL ---"
	@bash tests/tls13_sni_2649_test.sh
	@bash tests/tls13_schluesselarten_test.sh
	@bash tests/tls13_hrr_gruppen_test.sh
	@bash tests/tls12_handschlag_test.sh
	@bash tests/tls_version_weiche_test.sh
	@bash tests/tls_capabilities_test.sh
	@bash tests/tls13_rfc8448_test.sh
	@echo "--- OCSP-Stapling: beilegen, pruefen, Vorgabe weich/hart (#2579) ---"
	@bash tests/tls_ocsp_stapling_2579_test.sh
	@bash tests/tls_nullgeheimnis_test.sh
	@bash tests/crypto_wycheproof_test.sh
	@bash tests/ec_p384_test.sh
	@bash tests/tls_p384_test.sh
	@bash tests/tls_nativ_test.sh
	@bash tests/tls_interop_test.sh
	@bash tests/tls_wiederaufnahme_test.sh
	@bash tests/tls_fuzz_test.sh
	@bash tests/tls13_tlsfuzzer_test.sh
	@bash tests/tls13_interop_openssl_test.sh
	@bash tests/tls12_interop_openssl_test.sh
	@bash tests/tls13_interop_clients_2096_test.sh
	@echo "--- #2613: Firefox (NSS) gegen unseren Server, nginx gegen unseren Client ---"
	@bash tests/tls13_interop_firefox_nginx_2613_test.sh
	@bash tests/tls13_mtls_ablehnung_2096_test.sh
	@bash tests/crypto_konstantzeit_2096_test.sh
	@echo "--- #2615: Konstantzeit beim Signieren (ECDSA-Leiter, EcdsaSign, RSA) ---"
	@bash tests/crypto_konstantzeit_signieren_2615_test.sh
	@bash tests/tls13_rss_2096_test.sh
	@bash tests/tls13_0rtt_2578_test.sh
	@bash tests/dtls13_record_2580_test.sh
	@bash tests/dtls13_cookie_ack_2580_test.sh
	@bash tests/dtls13_handschlag_2580_test.sh
	@echo "--- #2630: DTLS-Sequenznummern je Epoche (RFC 9147 4.2.2) ---"
	@bash tests/dtls13_seq_epoche_2630_test.sh
# #2726: dtls13_cid_reassemblierung_2693_test stand hier. Der Test ist
# nicht-deterministisch rot (7 von 12 Laeufen; arm64 SIGSEGV unter qemu,
# riscv64 falscher CID-Inhalt, x86_64 nie) und brach damit JEDEN Lauf ab,
# auch auf Zweigen, die DTLS nicht beruehren. Der Test laeuft weiter mit --
# ueber tests/known-red.txt und das Ziel `test-known-red`; er ist nicht
# entfernt, sondern umgehaengt. Kommt er zurueck, gehoert die Zeile hierher und
# der Eintrag dort weg.
	@echo "--- #2690: DTLS-Signaturverfahren (ECDSA, RSA-PSS) ---"
	@bash tests/dtls13_schemata_2690_test.sh
	@echo "--- #2698: DTLS-Client prueft die Zertifikatskette ---"
	@bash tests/dtls13_kette_2698_test.sh
	@echo "--- #2692: DTLS-Client-Zertifikat (mTLS) ---"
	@bash tests/dtls13_mtls_2692_test.sh
	@echo "--- #2689: DTLS-Nachrichtengestalt gegen RFC 9147 ---"
	@bash tests/dtls13_rfc_gestalt_2689_test.sh
	@bash tests/ir_datei_builtins_test.sh
	@bash tests/unit_private_globals_test.sh
	@bash tests/ir_kein_stiller_ausdruck_test.sh
	@bash tests/riscv_zusicherung_test.sh
	@bash tests/adresse_von_test.sh
	@bash tests/abi_reste_test.sh
	@bash tests/ir_f64_negativ_test.sh
	@bash tests/ir_f64_reste_test.sh
	@bash tests/ir_string_escape_test.sh
	@bash tests/index_pchar_test.sh
	@bash tests/sema_reste_2137_test.sh
	@bash tests/ir_platzhalter_test.sh
	@bash tests/konst_f64_print_test.sh
	@bash tests/map_laufzeit_test.sh
	@bash tests/ir_reste_2147_test.sh
	@bash tests/sema_reste_2151_test.sh
	@bash tests/symlink_builtins_test.sh
	@bash tests/win64_literal_test.sh
	@echo "--- win64: argv ohne Quotes, Umgebung ueber GetEnvBlock (#2263, #2264) ---"
	@bash tests/win64_argv_umgebung_test.sh
	@echo "--- win64: lyxc.exe uebersetzt selbst (#2264) ---"
	@bash tests/win64_selbstbau_test.sh
	@bash tests/arm64_abi_reste_test.sh
	@bash tests/float_typen_2160_test.sh
	@bash tests/riscv_ffi_2162_test.sh
	@bash tests/ffi_ohne_import_2169_test.sh
	@bash tests/x86_register_locals_2114_test.sh
	@bash tests/time_trace_2174_test.sh
	@bash tests/symboltabellen_2175_test.sh
	@bash tests/ir_closures_test.sh
	@bash tests/ir_viele_argumente_test.sh
	@bash tests/closure_wert_test.sh
	@bash tests/generics_closure_reste_test.sh
	@bash tests/ir_bezeichner_herkunft_test.sh
	@bash tests/ir_generics_test.sh
	@bash tests/generics_x86_typen_test.sh
	@bash tests/android_shared_lib_test.sh
	@bash tests/ir_modulvar_init_test.sh
	@bash tests/x86_shared_lib_test.sh
	@bash tests/modulvar_init_x86_test.sh
	@bash tests/so_reste_2135_test.sh
	@bash tests/debug_tools_reste_test.sh
	@bash tests/ir_mmap_test.sh
	@bash tests/ir_sprungweite_test.sh
	@bash tests/argv_ir_test.sh
	@bash tests/thread_join_test.sh
	@bash tests/ir_lower_tempo_test.sh
	@bash tests/image_freestanding_test.sh
	@bash tests/cr3bp_halo_test.sh
	@bash tests/beispiel_aes_vector_test.sh
	@bash tests/beispiel_ldap_einheiten_test.sh
	@bash tests/ldap_rdn_test.sh
	@bash tests/lyu_konstanten_test.sh
	@bash tests/lyu_format_test.sh
	@bash tests/lyu_exporte_test.sh
	@bash tests/lyu_ir_test.sh
	@bash tests/erbe_ir_test.sh
	@bash tests/erbe_vmt_ir_test.sh
	@bash tests/erbfeld_ir_test.sh
	@bash tests/ctor_super_test.sh
	@bash tests/strconcat_speicher_test.sh
	@bash tests/lyu_ir_consumer_test.sh
	@bash tests/lyu_ressourcen_test.sh
	@bash tests/lyu_reste_2142_test.sh
	@echo "OK"
	@echo "--- Arrays mit Struct-/Klassen-Elementtyp (12 Pruefungen) ---"
	@bash tests/struct_array_test.sh
	@echo "OK"
	@echo "--- Capability-Argumente: Namen geprueft, Wirkung gemeldet (14 Pruefungen) ---"
	@bash tests/capability_args_test.sh
	@echo "OK"
	@echo "--- Versionsangaben stimmen ueberein ---"
	@bash tests/version_consistency_test.sh
	@echo "OK"
	@echo "--- Schmale Ganzzahltypen kuerzen beim Speichern (20 Pruefungen) ---"
	@bash tests/int_width_test.sh
	@echo "OK"
	@echo "--- Ganzzahlbreiten Ende-zu-Ende ---"
	@bash tests/e2e/test_int_widths.sh
	@echo "OK"
	@echo "--- Array-Bereichspruefung (12 Pruefungen) ---"
	@bash tests/bounds_check_test.sh
	@echo "OK"
	@echo "--- Array-Felder und Laenge (11 Pruefungen) ---"
	@bash tests/array_field_len_test.sh
	@echo "OK"
	@echo "--- Einheitentypen, @if und @energy (18 Pruefungen) ---"
	@bash tests/units_atif_energy_test.sh
	@echo "OK"
	@echo "--- CLI-Pruefung, globale Startwerte, Methodenzeiger (22 Pruefungen) ---"
	@bash tests/cli_globals_methodptr_test.sh
	@echo "OK"
	@echo "--- Capability-Pfade und Typinferenz (10 Pruefungen) ---"
	@bash tests/caps_ffi_inference_test.sh
	@echo "OK"
	@echo "--- Gemischte Arithmetik, try/catch, Build-Vorgabe (12 Pruefungen) ---"
	@bash tests/mixed_arith_trycatch_test.sh
	@echo "OK"
	@echo "--- Schmale Schreibzugriffe und fn-Zeiger-Konvention (12 Pruefungen) ---"
	@bash tests/narrow_store_test.sh
	@echo "OK"
	@echo "--- Array-Deklarationen: leeres Literal, append, mehrdimensional (11 Pruefungen) ---"
	@bash tests/array_decl_test.sh
	@echo "OK"
	@echo "--- Ressourcengrenze um jeden lyxc-Aufruf (7 Pruefungen) ---"
	@bash tests/lyxc_guard_coverage_test.sh
	@echo "--- #2686/#2687/#2681/#2683: Builtin- und Syscalloberflaeche auf jedem Ziel ---"
	@bash tests/ir_syscall_oberflaeche_2686_test.sh
	@echo "OK"
	@echo "--- Lastwache: Zeitmessungen urteilen nur ruhig (#2666) ---"
	@bash tests/lastwache_abdeckung_2666_test.sh
	@echo "OK"
	@echo "--- Enum-Member, doppelte Namen, Escape-Sequenzen (12 Pruefungen) ---"
	@bash tests/enum_escape_test.sh
	@echo "OK"
	@echo "--- stdlib: string, json, pack, result, log (14 Pruefungen) ---"
	@bash tests/stdlib_bundle_test.sh
	@echo "OK"
	@echo "--- stdlib: AES gegen FIPS-197, PQC-Level, Signale, std.fs (13 Pruefungen) ---"
	@bash tests/stdlib_bundle2_test.sh
	@echo "OK"
	@echo "--- Allokator-Pool: Korrektheit und Syscall-Zahl (9 Pruefungen) ---"
	@bash tests/alloc_pool_test.sh
	@echo "OK"
	@echo "--- stdlib: base64, regex, yaml, sha256, Socket-Select (12 Pruefungen) ---"
	@bash tests/stdlib_bundle3_test.sh
	@echo "OK"
	@echo "--- std.base64 gehaertet: Puffergrenze, ungueltige Zeichen, Padding (15 Pruefungen) ---"
	@bash tests/base64_haerte_test.sh
	@echo "OK"
	@echo "--- std.ini gehaertet: Puffergrenze, Maskierung, Freigabe (12 Pruefungen) ---"
	@bash tests/ini_haerte_test.sh
	@echo "OK"
	@echo "--- std.xml/std.html: Wohlgeformtheit, Parsen, Entities, Bilanz (14 Pruefungen) ---"
	@bash tests/xml_html_test.sh
	@echo "OK"
	@echo "--- std.json gehaertet: Rundlauf, Steuerzeichen, Struktur (8 Pruefungen) ---"
	@bash tests/json_haerte_test.sh
	@echo "OK"
	@echo "--- std.datetime/std.io: Locale, Zonenversatz, FloatToStr (9 Pruefungen) ---"
	@bash tests/datetime_float_test.sh
	@echo "OK"
	@echo "--- stdlib rechnet richtig: sort, pgp, math, pack, result, argv (14 Pruefungen) ---"
	@bash tests/stdlib_rechnen_test.sh
	@echo "OK"
	@echo "--- f64-Literale: Bitmuster gegen python (5 Pruefungen) ---"
	@bash tests/f64_literal_test.sh
	@echo "OK"
	@echo "--- Programmende ruft exit_group, nicht exit (7 Pruefungen) ---"
	@bash tests/exit_group_test.sh
	@echo "OK"
	@echo "--- FFI: Gleitkomma-Argumente nach SysV in xmm (7 Pruefungen) ---"
	@bash tests/ffi_float_test.sh
	@echo "OK"
	@echo "--- Vorgabewerte importierter Funktionen (7 Pruefungen) ---"
	@bash tests/import_defaults_test.sh
	@echo "OK"
	@echo "--- Struct als Feld, Wertsemantik, Feld-Array mit Klassen (13 Pruefungen) ---"
	@bash tests/struct_inline_wert_test.sh
	@echo "OK"
	@echo "--- std.math: Festkomma-Skalierung und Raender (14 Pruefungen) ---"
	@bash tests/math_festkomma_test.sh
	@echo "OK"
	@echo "--- f64-Typspur: Vorzeichen, con, Feld-Array, kleine Literale (11 Pruefungen) ---"
	@bash tests/f64_typspur_test.sh
	@echo "OK"
	@echo "--- asm: Operandenbindung und Portbefehle (9 Pruefungen) ---"
	@bash tests/asm_operanden_test.sh
	@echo "OK"
	@echo "--- arm64: Gleitkommavergleich (FCMP-Familie, 8 Pruefungen) ---"
	@bash tests/arm64_fcmp_test.sh
	@echo "OK"
	@echo "--- Diagnose-Schalter: Relokationen, Karte, Optimierstufe (17 Pruefungen) ---"
	@bash tests/diagnose_schalter_test.sh
	@echo "OK"
	@echo "--- defer eines durchlaufenen Rahmens, Zielangabe der IR-Meldung (10 Pruefungen) ---"
	@bash tests/defer_durchlaufener_rahmen_test.sh
	@echo "OK"
	@echo "--- Enum-Werte in con und globalen Startwerten (7 Pruefungen) ---"
	@bash tests/enum_con_test.sh
	@echo "OK"
	@echo "--- Struct-Typ vor seiner Deklaration benutzt (6 Pruefungen) ---"
	@bash tests/struct_vorwaerts_test.sh
	@echo "OK"
	@echo "--- Namensaufloesung: literale IP, /etc/hosts, resolv.conf (3 Pruefungen) ---"
	@bash tests/net_resolver_test.sh
	@echo "OK"
	@echo "--- HTTP-Kopfzeilen einzeln und gezaehlt, HTTPS-Rahmen (2 Pruefungen) ---"
	@bash tests/net_http_kopf_test.sh
	@echo "OK"
	@echo "--- std.db.mysql: Prepared Statements gegen MariaDB (6 Pruefungen) ---"
	@bash tests/db_mysql_prepared_test.sh
	@echo "OK"
	@echo "--- std.db.sqlite: REAL ueber FFI in beide Richtungen (3 Pruefungen) ---"
	@bash tests/db_sqlite_real_test.sh
	@echo "--- std.nn_store: Netze in SQLite (17 Pruefungen) ---"
	@bash tests/nn_store_test.sh
	@echo "--- examples/ml/nn_auto_mpg.lyx: Probetraining von vorn bis hinten (12 Pruefungen) ---"
	@bash tests/nn_beispiel_test.sh
	@bash tests/pg_live_test.sh
	@echo "OK"
	@echo "--- std.matrix: Mat3/Mat4/Vec3/Vec4 und ihre Fehlerfaelle (9 Gruppen) ---"
	@bash tests/matrix_test.sh
	@echo "OK"
	@echo "--- std.math: Sinus/Kosinus/Tangens gegen python (4 Pruefungen) ---"
	@bash tests/trig_accuracy_test.sh
	@echo "OK"
	@echo "--- std.io: Printf schreibt nicht mehr in ein String-Literal (5 Pruefungen) ---"
	@bash tests/printf_literal_test.sh
	@echo "OK"
	@echo "--- Archiv-Units: tar-prefix, iso-Verzeichnisse, rar-Uebersprungene, zip-Pfad/Zeit (14 Pruefungen) ---"
	@bash tests/archiv_units_test.sh
	@echo "OK"
	@echo "--- std.time: Kalenderrundlauf 1970-2050 (6 Pruefungen) ---"
	@bash tests/time_civil_test.sh
	@echo "OK"
	@echo "--- std.alloc: malloc_orpanic bricht ab statt zu drehen (7 Pruefungen) ---"
	@bash tests/alloc_orpanic_test.sh
	@echo "OK"
	@echo "--- Import-Namensraum: import X as m, m.Fn() bindet richtig (9 Pruefungen) ---"
	@bash tests/import_namensraum_test.sh
	@echo "OK"
	@echo "--- Builtin-Auswahl: Cast und Argumentzahl (7 Pruefungen) ---"
	@bash tests/builtin_dispatch_test.sh
	@echo "OK"
	@echo "--- Klassen-Lebenszyklus: dispose, new, override (11 Pruefungen) ---"
	@bash tests/class_lifecycle_test.sh
	@echo "OK"
	@echo "--- ebnf.md gegen den Compiler gemessen (12 Pruefungen) ---"
	@bash tests/ebnf_claims_test.sh
	@echo "OK"
	@echo "--- globale Aggregate: Arrays und Structs auf Modulebene (10 Pruefungen) ---"
	@bash tests/global_aggregate_test.sh
	@echo "OK"
	@echo "--- mehrdimensionale Arrays [N][M]T (8 Pruefungen) ---"
	@bash tests/multidim_array_test.sh
	@echo "OK"
	@echo "--- new T[n] mit Laufzeitlaenge (11 Pruefungen) ---"
	@bash tests/dynamic_array_new_test.sh
	@echo "OK"
	@echo "--- Ausnahmeweg: finally reicht weiter, defer laeuft, throw bricht ab (13 Pruefungen) ---"
	@bash tests/exception_unwind_test.sh
	@echo "OK"
	@echo "--- Frontend: Lambda/fn-Typ, Tupel-Muster, benannte Argumente, Pipe (25 Pruefungen) ---"
	@bash tests/frontend_calls_patterns_test.sh
	@echo "OK"
	@echo "--- FFI/Capabilities: link-Pflicht, @cap wirkt, Grant-Modell unbewertet (16 Pruefungen) ---"
	@bash tests/ffi_link_caps_test.sh
	@echo "OK"
	@echo "--- sema-Pruefungen ueber Unit-Grenzen, Methoden, Aliase, Attribute (21 Pruefungen) ---"
	@bash tests/sema_checks_test.sh
	@bash tests/sema_luecken_test.sh
	@echo "OK"
	@echo "--- Wert statt Adresse: Feldzugriff, Verkettung, Array-Parameter, FloatToStr (19 Pruefungen) ---"
	@bash tests/value_vs_address_test.sh
	@echo "OK"
	@echo "--- #2447: der Paketbaum traegt nur Vorkompilate (4 Pruefungen) ---"
	@bash tests/paket_ohne_quellen_test.sh
	@echo "OK"
	@echo "--- Grammatik-Hinweise: Generics, match-Auffangfall, StrNew, free, Closure (11 Pruefungen) ---"
	@bash tests/grammar_hints_test.sh
	@echo "OK"
	@echo "--- Handbuchseite: uebersetzt, deckt --help, mandb indiziert sie (14 Pruefungen) ---"
	@bash tests/manpage_test.sh
	@echo "OK"
	@echo "--- CLI sagt die Wahrheit: stdlib-Pfad, wirksame Schalter, RISC-V (19 Pruefungen) ---"
	@bash tests/cli_truth_test.sh
	@echo "OK"
	@echo "--- Capability-Tor: signal-Pfad, FFI-Schluessel, Groessenparameter, fcntl, TLS (19 Pruefungen) ---"
	@bash tests/capabilities_ffi_test.sh
	@echo "OK"
	@echo "--- Codegen-Werte: uint64-Division, con-Vorwaertsreferenz, Einheitentypen (15 Pruefungen) ---"
	@bash tests/codegen_werte_test.sh
	@echo "OK"
	@echo "--- Backend-Opcodes und VerifyIntegrity: kein stiller Default mehr (18 Pruefungen) ---"
	@bash tests/backend_opcodes_test.sh
	@echo "OK"
	@echo "--- f64-Typspur: globale, Array-Elemente, Felder, Casts (13 Pruefungen) ---"
	@bash tests/f64_typspur_test.sh
	@echo "OK"
	@echo "--- StringBuilder waechst, r-Literal, Methodenrueckgabe (11 Pruefungen) ---"
	@bash tests/stringbuilder_rawstring_test.sh
	@echo "OK"
	@echo "--- Map mit Zeichenketten-Schluesseln: Inhalt statt Adresse (12 Pruefungen) ---"
	@bash tests/map_string_keys_test.sh
	@echo "OK"
	@echo "--- POSIX-Schicht: pthread, fork/exec/wait/kill, Pdf/Svg (14 Pruefungen) ---"
	@bash tests/posix_layer_test.sh
	@echo "OK"
	@echo "--- Zusicherungen in den IR-Backends: Division prueft wieder (13 Pruefungen) ---"
	@bash tests/assert_opcodes_test.sh
	@echo "OK"
	@echo "--- freistehendes Kernel-Ziel: kein Syscall, RDI bleibt unberuehrt (22 Pruefungen) ---"
	@bash tests/kernel_target_test.sh
	@echo "OK"
	@echo "--- jede Unit der Standardbibliothek ist importierbar (dauert einige Minuten) ---"
	@bash tests/std_import_test.sh
	@echo "OK"
	@echo "--- TextMate-Grammatik: Schluesselwoerter und Typen vollstaendig ---"
	@bash tests/syntax/test_grammar.sh
	@echo "OK"
	@echo "--- Generics: Typparameter (15 Pruefungen) ---"
	@bash tests/generics_typeparam_test.sh
	@echo "OK"
	@echo "--- Aufruf ueber indizierten Ausdruck wird abgewiesen (6 Pruefungen) ---"
	@bash tests/indexed_call_reject_test.sh
	@echo "OK"
	@echo "--- Inline-Array als Struct-Feld (6 Pruefungen) ---"
	@bash tests/inline_array_field_test.sh
	@echo "OK"
	@echo "--- zstd: Decoder ueber einen Groessenbereich (#1027) ---"
	@bash tests/zstd_measure.sh
	@echo "OK"
	@echo "--- macOS-Backend: BSD-Socket-Syscallnummern (12 Pruefungen) ---"
	@bash tests/macos_socket_syscalls_test.sh
	@echo "OK"
	@echo "--- Print/PrintLn mit Aufruf-Ergebnis (6 Pruefungen) ---"
	@bash tests/print_call_result_test.sh
	@echo "OK"
	@echo "--- Print/PrintLn geben f64 aus (7 Pruefungen) ---"
	@bash tests/print_f64_test.sh
	@echo "OK"
	@echo "--- pub wird beim Import ausgewertet (6 Pruefungen) ---"
	@bash tests/pub_visibility_test.sh
	@echo "OK"
	@echo "--- Builtin-IDs: Belegungsliste, Eindeutigkeit, Backend-Abdeckung (4 tests) ---"
	@bash tests/builtin_id_test.sh
	@echo "OK"
	@echo "--- Kurzschluss von && und || (10 tests) ---"
	@bash tests/shortcircuit_test.sh
	@echo "OK"
	@echo "--- match: Mustervergleich (15 tests) ---"
	@bash tests/match_patterns_test.sh
	@echo "OK"
	@echo "--- defer an der Blockgrenze (11 tests) ---"
	@bash tests/defer_block_test.sh
	@bash tests/defer_argument_zeitpunkt_2380_test.sh
	@bash tests/defer_grenzen_2385_test.sh
	@echo "OK"
	@echo "--- Kernsprache (.lyx-Suite) ---"
	@bash tests/run_lyx_suite.sh tests/suite-core.txt "Kernsprache"
	@echo "OK"
	@echo "--- Funktions- und Methodenzeiger (9 Suiten) ---"
	@bash tests/arity_check_test.sh
	@bash tests/methoden_stelligkeit_2673_test.sh
	@bash tests/asm_block_test.sh
	@bash tests/elf_reloc_test.sh
	@bash tests/fnptr_field_test.sh
	@bash tests/inline_fnptr_test.sh
	@bash tests/local_fnptr_test.sh
	@bash tests/method_ptr_test.sh
	@bash tests/method_ptr_xmod_test.sh
	@bash tests/import_fn_wert_test.sh
	@echo "OK"
	@echo "--- Geometrie-/Result-Units (Struct-Literal-Umbau, 31 Prüfungen) ---"
	./lyxc --std-path=std tests/geom_units_test.lyx -o /tmp/lyxc_geom_test
	@/tmp/lyxc_geom_test > /dev/null
	@rm -f /tmp/lyxc_geom_test
	@echo "OK"
	@echo "--- LYXOS @capabilities → CAPS-TLV-Mapping (6 tests) ---"
	@bash tests/lyxos_caps_tlv_test.sh
	@echo "--- LYXOS importierte-Klassen-Methoden-Dispatch (1 test) ---"
	@bash tests/lyxos_imported_class_dispatch_test.sh
	@echo "OK"
	@echo "OK"
	@echo "--- LX-36: Lifecycle Descriptor ---"
	./lyxc --std-path=. tests/lx36_lifecycle_test.lyx -o /tmp/lyxc_lx36_test
	@/tmp/lyxc_lx36_test
	@rm -f /tmp/lyxc_lx36_test

	@echo "--- net_frame: kernel-safe frame units (45 tests) ---"
	./lyxc --std-path=. tests/net_frame_test.lyx -o /tmp/lyxc_net_frame_test
	@/tmp/lyxc_net_frame_test
	@rm -f /tmp/lyxc_net_frame_test

	@echo "--- sec_wp26: alloc()/calloc() Integer-Overflow + Zero-Alloc (18 tests) ---"
	./lyxc --std-path=. tests/sec_wp26_alloc_test.lyx -o /tmp/lyxc_sec_wp26_test
	@/tmp/lyxc_sec_wp26_test
	@rm -f /tmp/lyxc_sec_wp26_test
	@echo "OK"

	@echo "--- sec_wp27: read()-Fehlerbehandlung OOB (7 tests) ---"
	@bash tests/sec_wp27_read_test.sh
	@echo "OK"

	@echo "--- sec_ffi: FFI-Sandbox Fail-Closed (4 tests) ---"
	@bash tests/sec_ffi_failclosed_test.sh
	@echo "OK"

	@echo "--- sec_dns: DNS rdata OOB-Härtung (5 tests) ---"
	@bash tests/sec_dns_oob_test.sh
	@echo "OK"

	@echo "--- sec_tls: TLS Hostname-Verifikation (5 tests) ---"
	@bash tests/sec_tls_hostname_test.sh
	@echo "--- #2647: Client prueft die Kette wirklich (leere Liste, falscher Name) ---"
	@bash tests/tls13_kette_gegenprobe_2647_test.sh
	@echo "OK"

	@echo "--- sec_stdpath: --std-path off-by-one (2 tests) ---"
	@bash tests/sec_stdpath_test.sh
	@echo "OK"

	@echo "--- sec_wp28: kernel-mode-guard allowlist (20 tests) ---"
	@bash tests/sec_wp28_kernel_guard_test.sh
	@echo "OK"

	@echo "--- sec_wp29: Ed25519-Lizenzverifikation (20 tests) ---"
	./lyxc --std-path=. tests/sec_wp29_ed25519_test.lyx -o /tmp/lyxc_sec_wp29_test
	@/tmp/lyxc_sec_wp29_test
	@rm -f /tmp/lyxc_sec_wp29_test
	@echo "OK"

	@echo "--- sec_wp30: HTTP Custom-Header CRLF-Injection (20 tests) ---"
	./lyxc --std-path=. tests/sec_wp30_crlf_test.lyx -o /tmp/lyxc_sec_wp30_test
	@/tmp/lyxc_sec_wp30_test
	@rm -f /tmp/lyxc_sec_wp30_test
	@echo "OK"

	@echo "--- sec_wp31: Dateigrößen-Limit FileReadAll (20 tests) ---"
	@bash tests/sec_wp31_filesize_test.sh
	@echo "OK"

	@echo "--- sec_wp32: TOCTOU ms_appendMetaSafe (20 tests) ---"
	@bash tests/sec_wp32_toctou_test.sh
	@echo "OK"

	@echo "--- sec_wp33: String-Library Bounds-Hardening (20 tests) ---"
	@bash tests/sec_wp33_string_bounds_test.sh
	@echo "OK"

	@echo "--- sec_wp34: Codegen-Buffer-Größenlimit (20 tests) ---"
	@bash tests/sec_wp34_codegen_buffer_test.sh
	@echo "OK"

	@echo "--- sec_wp35: LYU-Parser symCount-Limit (20 tests) ---"
	@bash tests/sec_wp35_lyu_symcount_test.sh
	@echo "OK"

	@echo "--- sec_wp36: SecureZero Compiler-Barriere (20 tests) ---"
	@bash tests/sec_wp36_securezero_test.sh
	@echo "OK"

	@echo "--- sec_wp37: RandInt64 Fehlerbehandlung (20 tests) ---"
	@bash tests/sec_wp37_randint64_test.sh
	@echo "OK"

	@echo "--- Mathematik-Units: Fuzz gegen Python-Referenzen (7 Einheiten) ---"
	@bash tests/lyx_units_fuzz_test.sh
	@echo "OK"

test-lyxos: lyxc
	@echo "=== LyxOS Integrations-Kompilierungstest ==="
	@for f in \
		tests/lyxos/lx00_lbf_magic.lyx \
		tests/lyxos/lx03_entry.lyx \
		tests/lyxos/lx04_io.lyx \
		tests/lyxos/lx05_alloc.lyx \
		tests/lyxos/lx06_fs.lyx \
		tests/lyxos/lx08_net.lyx \
		tests/lyxos/lx09_spawn.lyx \
		tests/lyxos/lx10_mutex.lyx \
		tests/lyxos/lx11_timer.lyx \
		tests/lyxos/lx12_pledge.lyx \
		tests/lyxos/lx13_parallel.lyx \
		tests/lyxos/lx14_ai_infer.lyx \
		tests/lyxos/lx21_two_ret.lyx \
		tests/lyxos/lx25_block_header.lyx \
		tests/lyxos/lx26_genesis.lyx \
		tests/lyxos/lx27_tlv.lyx \
		tests/lyxos/lx28_sections.lyx; do \
		printf "  %-40s" "$$f"; \
		./lyxc $$f --target=lyxos --emit=lbf -o /tmp/lyxos_test.lbf \
			&& echo "OK" \
			|| (echo "FAIL" && exit 1); \
	done
	@rm -f /tmp/lyxos_test.lbf
	@echo "=== Alle LyxOS-Tests kompiliert ==="

snapshot: lyxc
	@bash tests/run_snapshot_tests.sh

snapshot-update: lyxc
	@bash tests/run_snapshot_tests.sh --update

# ── Paketierung ───────────────────────────────────────────────────────────────

# Auslieferbaum je Backend unter build/<backend>/ — Binary, zielabhaengige
# .lyu und Datendateien in einem Verzeichnis, aus dem sich ein Installer
# bauen laesst. Getrennt vom .deb, weil das .deb nur x86-64-Linux kennt.
#
# Warum je Backend ein eigener Unit-Baum: eine .lyu ist zielabhaengig
# (std/math.lyx als linux und als win64 ergibt zwei verschiedene Dateien).
# Ein gemeinsames include/ waere fuer jedes Ziel ausser einem still falsch.
dist: lyxc
	@bash tools/build_dist.sh

dist-win64: lyxc
	@bash tools/build_dist.sh win64

dist-linux: lyxc
	@bash tools/build_dist.sh linux-x86_64

# Fertiges .deb mit Version und Architektur im Namen. Das Skript füllt den
# Paketbaum (std, data, KassenSichV), räumt verwaiste Dateien weg, stempelt
# DEBIAN/control und prüft anschließend, was tatsächlich im Paket liegt.
# `package` (darunter) baut ohne diese Prüfungen und ohne Architektur im Namen.
deb: units-baeume install-data
	@bash tools/make_deb.sh $(DEB_ARCH)

# #2447: `sync-units-src` stand hier als erste Abhaengigkeit und kopierte die
# .lyx-Quelltexte in den Paketbaum. Das Paket liefert keine mehr aus; die .lyu
# erzeugt `precompile-units` direkt an ihren Platz im Baum.
package: units-baeume install-bin install-data
	dpkg-deb --build $(PKG_DIR) $(DEB_NAME)
	@echo ""
	@echo "Paket fertig: $(DEB_NAME)"

# #2447: Hier stand `sync-units-src`. Es kopierte std/, data/ und KassenSichV/
# als .lyx in den Paketbaum, weil der Import-Resolver .lyx vor .lyu bevorzugt
# und die gepackten Quelltexte damit funktional massgeblich waren. Seit #2447
# liefert das Paket keinen Quellcode mehr aus: die Quellen kommen aus dem
# LPM-Paket `std` (#2448), und im Paket liegen nur die Vorkompilate.
#
# Das Ziel ist ersatzlos weg und nicht bloss leer: ein leeres Ziel, das
# weiterhin aufgerufen wird, sieht wie eine Massnahme aus und ist keine.

# Pass 1 DARF scheitern: eine Unit, deren Import noch kein .lyu hat, kommt erst
# im zweiten Lauf durch — deshalb `-k` und das verworfene stderr, dessen
# Meldungen hier Erwartung und nicht Befund sind. Streng ist Pass 2 (kein `-k`):
# was dort noch scheitert, bricht den Lauf ab.
#
# Was dieses Ziel NICHT leistet: es laeuft nur bei `make package`. Wer eine Unit
# hinzufuegt und es nicht fahrt, checkt einen Paketbaum ohne deren .lyu ein --
# 15 Units waren so unbemerkt ohne Vorkompilat (#2444). Dagegen wacht
# tests/paket_lyu_vollstaendig_test.sh im `test`-Ziel.
# #2536: jeden Baum aus LYU_BAEUME bauen und PRUEFEN.
#
# Der Bau laeuft hier mit `-k` und sein Ergebnis wird verworfen; geurteilt wird
# nicht am Rueckgabewert des Compilers, sondern am BAUM:
# tools/lyu_baum_pruefen.sh zaehlt, was fehlt, und haelt es gegen
# tools/dist_units_ausnahmen_<arch>.txt. Der Grund ist zielbedingt: fuer lyxos
# uebersetzen neun Units NICHT und sollen es nicht (Bluetooth-Sockets, rohe
# Linux-Wrapper, security_ext_x86). Pass 2 von precompile-units ist streng und
# braeche daran ab, obwohl der Baum in Ordnung ist.
#
# Der Pruefer urteilt in BEIDE Richtungen: eine unerklaerte Luecke ist ein
# Fehler, und ein Eintrag, dessen Unit wieder uebersetzt, ebenfalls -- sonst
# verfault die Liste und verdeckt den naechsten echten Fall.
units-baeume: lyxc
	@# Die Liste bestimmt den INHALT des Pakets, nicht nur den Bau: ein Baum, der
	@# von einem frueheren Lauf noch dasteht, wuerde sonst mitgepackt. Genau so
	@# ist beim Entwickeln dieser Regel ein 274-MB-lyxos-Baum in ein `make deb`
	@# geraten und hat es an der Plattenquote scheitern lassen.
	@for d in $(PKG_DIR)/usr/include/lyx/units/*/; do \
	  [ -d "$$d" ] || continue; \
	  n="$$(basename "$$d")"; \
	  case " $(LYU_BAEUME) " in \
	    *" $$n "*) ;; \
	    *) if [ "$$(git ls-files "$$d" 2>/dev/null | wc -l)" -gt 0 ]; then \
	         echo "units/$$n steht nicht in LYU_BAEUME, traegt aber VERSIONIERTE Dateien." >&2; \
	         echo "Das Loeschen eines eingecheckten Baums ist kein Nebeneffekt eines Paketbaus." >&2; \
	         echo "Entweder nach LYU_BAEUME aufnehmen oder bewusst entfernen (git rm -r $$d)." >&2; \
	         exit 1; \
	       fi; \
	       echo "   entferne nicht gelisteten Baum units/$$n"; rm -rf "$$d" ;; \
	  esac; \
	done
	@for a in $(LYU_BAEUME); do \
	  case "$$a" in \
	    x86_64)     z="" ;; \
	    lyxos)      z="--target=lyxos" ;; \
	    arm64)      z="--target=arm64" ;; \
	    riscv64)    z="--target=riscv64" ;; \
	    macosx64)   z="--target=macos-x86_64" ;; \
	    x86_64_win) z="--target=win64" ;; \
	    win_arm64)  z="--target=windows-arm64" ;; \
	    arm_cm)     z="--target=arm-cm" ;; \
	    xtensa)     z="--target=xtensa" ;; \
	    *) echo "LYU_BAEUME: '$$a' ist kein Baumname aus LyuArchName (src/lyu_reader.lyx)." >&2; \
	       echo "Gueltig: x86_64 arm64 x86_64_win macosx64 riscv64 xtensa win_arm64 arm_cm lyxos" >&2; \
	       exit 1 ;; \
	  esac; \
	  echo "== Unit-Baum $$a ($${z:-Standardziel}) =="; \
	  $(MAKE) --no-print-directory -k LYU_ARCH=$$a LYU_TARGET="$$z" precompile-units \
	    > .lyu_bau_$$a.log 2>&1 || true; \
	  if ! bash tools/lyu_baum_pruefen.sh $$a "$$z"; then \
	    echo "  Der Bau des Baums steht in .lyu_bau_$$a.log -- dort steht der"; \
	    echo "  GRUND, warum eine Unit fehlt oder alt ist. #2696: bis dahin ging"; \
	    echo "  die Ausgabe nach /dev/null, und die Pruefung zaehlte nur Dateien."; \
	    exit 1; \
	  fi; \
	done

precompile-units: lyxc
	@echo "Pass 1: Kompiliere Units..."
	@$(MAKE) --no-print-directory -k $(UNITS_LYU) $(DATA_LYU) 2>/dev/null; true
	@echo "Pass 2: Kompiliere abhängige Units..."
	$(MAKE) --no-print-directory $(UNITS_LYU) $(DATA_LYU)
	@echo "$(words $(UNITS_LYU) $(DATA_LYU)) Units vorkompiliert."

# Mitgelieferte Datendateien in den Paketbaum. Derzeit nur share/pci.ids
# (PCI-ID-Datenbank, von std/hardware/pci_ids.lyx zur Laufzeit gelesen).
# Sie wird bewusst NICHT zu einer Lyx-Datenunit uebersetzt: eine generierte
# Unit dieser Groesse bringt lyxc zum Absturz.
install-data:
	@echo "Installiere share/ -> $(SHARE_DST)/"
	@mkdir -p $(SHARE_DST)
	cp share/pci.ids $(SHARE_DST)/pci.ids
	cp share/pci.ids.LICENSE $(SHARE_DST)/pci.ids.LICENSE

install-bin: lyxc
	@echo "Installiere lyxc -> $(BIN_DST)/"
	cp lyxc $(BIN_DST)/lyxc
	chmod 755 $(BIN_DST)/lyxc

$(UNITS_DST)/%.lyu: std/%.lyx lyxc
	@mkdir -p $(dir $@)
	@echo "  precompile $<"
	./lyxc --std-path=. $(LYU_TARGET) $(LYU_OBJCODE) --compile-unit $< -o $@

$(DATA_DST)/%.lyu: data/%.lyx lyxc
	@mkdir -p $(dir $@)
	@echo "  precompile $<"
	./lyxc --std-path=. $(LYU_TARGET) $(LYU_OBJCODE) --compile-unit $< -o $@

# ── Keygen (nicht für Endkunden — nur intern verwenden) ──────────────────────

# Baut lyxc-keygen mit dem Seed-Binary (kein lyxc nötig).
# NICHT ins Paket aufnehmen — nur lokal für die Schlüssel-Ausstellung nutzen.
keygen:
	$(ULIMIT_VM) $(SEED) src/lyxc_keygen.lyx -I src -o lyxc-keygen

# ── Aufräumen ─────────────────────────────────────────────────────────────────

clean:
	rm -f lyxc lyxc.new lyxc-keygen build/unit_deps.mk build/unit_deps.mk.neu

# Alle uebersetzbaren .lyx-Tests ausserhalb von `make test` (Inventur zu #1004).
# Dauert rund fuenf Minuten und ist deshalb nicht Teil von `make test`.
.PHONY: test-lyx
# Externe Tests: uebersetzen ohne Zugangsdaten pruefen (#1004).
# Ausgefuehrt werden sie nicht — sie brauchen AWS, Cloudflare, Postgres o.ae.
test-external: lyxc
	@echo "=== Externe Tests: Uebersetzbarkeit ==="
	@bash tests/run_external_compile.sh

test-lyx: lyxc
	@bash tests/run_lyx_suite.sh tests/suite-full.txt "Vollsuite"

# Die 268 .lyx-Dateien unter tests/lyx/** mit ihren .expected-Dateien. Der
# Runner dafuer lag seit jeher im Repo, hing aber an keinem Ziel — bemerkt
# wurde das erst, als die Abdeckungspruefung rekursiv suchte (#1112). Bekannt
# rote Eintraege stehen in tests/known-red.txt (#1153); nicht Teil von
# `make test`, weil ein Teil davon Soundkarte oder MySQL braucht.
.PHONY: test-lyx-integration
test-lyx-integration: lyxc
	@bash tests/run_lyx_tests.sh

# Die .sh-Eintraege aus tests/known-red.txt. Sie laufen, ihr Fehlschlag ist
# erwartet und bricht nichts ab — aber wenn einer wieder gruen wird, wird
# DIESES Ziel rot, damit der Eintrag verschwindet statt zu veralten.
# #2418: `!flaky` wirkt jetzt AUCH hier. Die Markierung ist in
# tests/known-red.txt seit #1153 beschrieben ("ohne die Markierung faerbt
# jeder zufaellige Durchlauf das Ziel rot, weil ein bekannt roter Test gruen
# wurde"), war aber nur in tests/run_lyx_tests.sh umgesetzt — fuer die
# .lyx-Eintraege. Dieses Ziel schnitt `!flaky` bloss aus dem Pfad und
# behandelte den Eintrag wie jeden anderen.
#
# Folge: ein .sh-Eintrag, der NUR UNTER LAST faellt, war hier nicht
# unterbringbar. Gruen lief er oft, und jeder gruene Lauf machte das Ziel rot.
#
# Ein markierter Eintrag meldet seinen gruenen Lauf weiterhin — er bleibt
# sichtbar —, faerbt das Ziel aber nicht. Unmarkierte Eintraege verhalten
# sich unveraendert: wird einer gruen, wird das Ziel rot, damit die Liste
# nicht stillschweigend veraltet. Beide Seiten sind geprueft.
.PHONY: test-known-red
test-known-red: lyxc
	@fail=0; n=0; nf=0; \
	while read -r line; do \
	  line="$${line%%\#*}"; line="$$(printf '%s' "$$line" | sed -e 's/[[:space:]]*$$//')"; \
	  flaky=0; \
	  case "$$line" in *!flaky) flaky=1; line="$$(printf '%s' "$$line" | sed -e 's/[[:space:]]*!flaky$$//')" ;; esac; \
	  case "$$line" in ''|*.lyx) continue ;; esac; \
	  n=$$((n+1)); \
	  if bash "$$line" >/dev/null 2>&1; then \
	    if [ "$$flaky" = 1 ]; then \
	      echo "gruen (flaky) $$line — faellt nur unter Last, Eintrag bleibt"; \
	      nf=$$((nf+1)); \
	    else \
	      echo "WIEDER GRUEN $$line — Eintrag aus tests/known-red.txt streichen"; \
	      fail=$$((fail+1)); \
	    fi; \
	  else \
	    echo "bekannt rot   $$line"; \
	  fi; \
	done < tests/known-red.txt; \
	echo "known-red (.sh): $$n geprueft, $$fail unerwartet gruen, $$nf flaky-gruen"; \
	test $$fail -eq 0

# ── Gerätelauf (#2599) ────────────────────────────────────────────────────
# Laesst ein Lyx-Programm WIRKLICH auf LyxOS laufen und sammelt sein Urteil
# ueber die serielle Leitung ein. Bis dahin wurde fuer lyxos nur UEBERSETZT,
# und jede Aussage ueber das Ziel war eine Aussage ueber den Uebersetzer.
#
# NICHT in `make test`, mit Grund: der Lauf braucht ein gebautes LyxOS-Abbild
# (aus dem lyx-os-Repo, das dieses Projekt nur liest), QEMU, mtools, OVMF und
# rund 400 MB Platz, und er dauert zwei Bootvorgaenge lang. Fehlt etwas, sagt
# der Test SKIP und benennt WAS fehlt. In der CI gibt es kein Abbild; dort
# wuerde das Ziel nur ueberspringen.
.PHONY: test-geraet
test-geraet: lyxc
	@echo "=== Geraetelauf auf LyxOS in QEMU (#2599) ==="
	@# Die Nutzlast gehoert zum Ziel: fehlt sie, scheitert der Lauf sonst erst
	@# nach zwei Bootvorgaengen an einer fehlenden Marke.
	@test -f tests/lyxos_geraet/probe0.lyx || { \
	  echo "FEHLT: tests/lyxos_geraet/probe0.lyx -- die Nutzlast des Geraetelaufs"; exit 1; }
	@bash tests/lyxos_geraet_2599_test.sh

# LyxOS-Tests aus tests/ (nicht tests/lyxos/ -- dafuer gibt es `test-lyxos`).
# Nur uebersetzen, der erzeugte Code laeuft nicht auf dem Buildhost.
# #2635: Der Abgleich gegen das LyxOS-Repo hat sein EIGENES Ziel, weil er ueber
# einen fremden Arbeitsstand urteilt. In `make test` ist die Abweichung eine
# laute Nachricht (tests/lyxos_syscall_ist_test.sh) -- dort ist sie kein Befund
# ueber diesen Baum, und als Fehlschlag verdeckte sie die rund 600 Pruefungen
# hinter ihrer Rezeptzeile. Hier ist sie die einzige Pruefung und verdeckt
# nichts, also darf sie rot werden.
#
# Gehoert in den Nachweis, sobald das Kernelteam Syscalls landet; der Weg zum
# Gruen steht in der Meldung des Werkzeugs.
.PHONY: test-lyxos-abgleich
test-lyxos-abgleich:
	@echo "=== Syscall-Abgleich gegen das LyxOS-Repo (#1795, #2635) ==="
	@# rc 2 = LyxOS-Repo nicht lesbar. Auf dem CI-Laeufer ist das der Normalfall,
	@# und ein roter Test aus Umgebungsgruenden sagt nichts ueber den Code --
	@# deshalb SKIP. rc 1 (Abweichung) bleibt rot: dann ist der abgelegte Stand
	@# wirklich hinterher. LYXOS_REPO setzen, um ihn hier zu pruefen.
	@bash tools/lyxos_syscall_abgleich.sh; rc=$$?; \
	if [ "$$rc" = "2" ]; then \
	  echo "SKIP: LyxOS-Repo nicht da (LYXOS_REPO setzen) -- nichts zu vergleichen."; \
	  exit 0; \
	fi; \
	exit $$rc

.PHONY: test-messung
# #2666: Die Zeitmessungen gebuendelt auf einer RUHIGEN Maschine fahren.
#
# Im `test`-Ziel stehen sie weiter, lassen sich dort aber selbst aus, wenn die
# Maschine nicht ruhig ist — sonst urteilt der Lauf gegen die Last, die er
# selbst erzeugt (gemessen: zwei Laeufe, derselbe Compiler, zwei verschiedene
# rote Tests). Hier wird ohne Fremdlast gemessen; LASTWACHE_AUS=1 erzwingt das
# Urteil, wenn man die Auslassung gerade nicht will.
#
#   make test-messung                 # urteilt, wenn die Maschine ruhig ist
#   LASTWACHE_AUS=1 make test-messung # urteilt in jedem Fall
test-messung: lyxc
	@fail=0; n=0; aus=0; \
	while read -r t; do \
	  case "$$t" in ''|\#*) continue ;; esac; \
	  n=$$((n+1)); \
	  echo "--- $$t"; \
	  if bash tests/$$t; then \
	    :; \
	  else \
	    echo "FAIL $$t"; fail=$$((fail+1)); \
	  fi; \
	done < tests/messung-tests.txt; \
	echo "Messsuite: $$n Tests, $$fail rot"; \
	test $$fail -eq 0

.PHONY: test-lyxos-units
test-lyxos-units: lyxc
	@fail=0; n=0; rot=0; auferstanden=""; \
	while read -r t; do \
	  case "$$t" in ''|\#*) continue ;; esac; \
	  n=$$((n+1)); \
	  bekannt=0; \
	  if [ -f tests/lyxos-known-red.txt ] && \
	     sed 's/#.*//' tests/lyxos-known-red.txt | grep -qx "[[:space:]]*$$t[[:space:]]*"; then bekannt=1; fi; \
	  if ./lyxc --std-path=. --target=lyxos tests/$$t.lyx -o /tmp/lyxos_$$t >/dev/null 2>&1; then \
	    if [ $$bekannt -eq 1 ]; then \
	      echo "UNERWARTET GRUEN $$t — Eintrag in tests/lyxos-known-red.txt entfernen"; \
	      auferstanden="$$auferstanden $$t"; \
	    fi; \
	  else \
	    if [ $$bekannt -eq 1 ]; then \
	      rot=$$((rot+1)); \
	    else \
	      echo "FAIL $$t"; fail=$$((fail+1)); \
	    fi; \
	  fi; \
	done < tests/suite-lyxos.txt; \
	echo "LyxOS-Suite: $$((n-fail-rot))/$$n uebersetzen, $$rot bekannt rot (#1939), $$fail unerwartet rot"; \
	if [ -n "$$auferstanden" ]; then \
	  echo "Diese Eintraege sind ueberholt:$$auferstanden"; exit 1; \
	fi; \
	test $$fail -eq 0
