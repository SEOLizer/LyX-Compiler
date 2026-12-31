# Root Makefile — Lyx Bootstrap Compiler
#
# Der Lyx-Compiler ist vollständig selbstkompilierend (100% self-hosted).
# Quelle:  src/lyxc.lyx
# Seed:    src/lyxc_bootstrap  (singularitätsverifiziertes Binary; nicht im Baum,
#          tools/seed_holen.sh holt ihn als Release-Asset, #3618)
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

VERSION   := 1.3.20C
VERSION_DATE := 2026-12-31
# Laeufer der Testskripte. Vorgabe `bash`, also der Normalbetrieb. Ein Vorsatz
# laesst sich darueber einhaengen, ohne eine der 674 Aufrufzeilen anzufassen:
#
#     make test TESTRUNNER="bash tools/testzeit.sh"   # Laufzeit je Test
#
# Die Sonde gibt Rueckgabewert und Ausgabe unveraendert durch, das Urteil des
# Laufs bleibt also dasselbe.
TESTRUNNER ?= bash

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
# Ueberschreibbar: `make package LYU_OBJCODE=--without-objcode` baut ohne Abbilder.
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

.PHONY: bench bench-list bench-doctor bench-report build bootstrap singularity lint test test-messung test-external test-lyxos test-lyx-integration test-known-red snapshot snapshot-update clean package precompile-units install-bin install-data lic_build_flags keygen deb dist dist-win64 dist-linux zip-win64 zip-win-arm64 zip-windows

# #3101: ein nacktes `make` baut den Compiler. Ohne diese Zeile war die erste
# Regel im Makefile das Ziel — build/unit_deps.mk —, und `make` endete im
# frischen Checkout mit rc=0, ohne dass ein ./lyxc entstand.
.DEFAULT_GOAL := build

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
build: seed-holen lic_build_flags lic_secret
	$(ULIMIT_VM) $(SEED) $(SRC) -o lyxc

# #1726: `bootstrap` haengt von `lyxc` ab, aber es gab keine Regel dieses
# Namens — das Ziel war schlicht die gebaute Binary im Wurzelverzeichnis, und
# die ist git-ignoriert. In einem frischen Checkout oder Worktree endete
# `make bootstrap` deshalb mit "Keine Regel vorhanden, um das Ziel 'lyxc' zu
# erstellen", obwohl der Seed genau dafuer da ist.
#
# Die Regel hat BEWUSST keine Voraussetzungen: so laeuft sie nur, wenn die
# Datei fehlt. Mit `lyxc: $(SEED)` wuerde make sie jedes Mal ueberschreiben,
# sobald der Seed neuer ist — also direkt nach jedem Verankern, und der
# gerade gebaute Compiler waere weg.
lyxc:
	@test -f $@ || { bash tools/seed_holen.sh && echo "  [kein ./lyxc — Seed $(SEED) wird uebernommen]" && cp $(SEED) $@ && chmod +x $@; }

# Selbstkompilierung: lyxc kompiliert sich selbst (nimmt den Seed, wenn keins da ist)
bootstrap: lyxc lic_build_flags lic_secret
	$(ULIMIT_VM) ./lyxc $(SRC) -o lyxc.new
	mv lyxc.new lyxc

# Singularitätsprüfung: S3 (Seed→Quelle) == S4 (S3→Quelle)
# Hinweis: Der Seed kompiliert die große Quelle in bis zu 5 Versuchen
# (ASLR-bedingte non-deterministische Crashes bei großem Adressraum).
# #2955: Die Pruefsumme des Seeds steht als Datei im Repo und wird hier
# gegengeprueft. Vorher stand der verankerte Stand nur im Commit-Text, es gab
# also nichts, wogegen man pruefen konnte: ein versehentlicher oder stiller
# Austausch des Seeds waere nicht aufgefallen, und `singularity` waere mit dem
# ausgetauschten Seed weiter gruen gewesen (es belegt Selbstkonsistenz, nicht
# Herkunft). Die Herkunft der Kette steht in BOOTSTRAP.md.
seed-holen:
	@bash tools/seed_holen.sh

seed-pruefen: seed-holen
	@sha256sum -c src/lyxc_bootstrap.sha256 \
		|| (echo "Seed weicht von src/lyxc_bootstrap.sha256 ab." && \
		    echo "Nach einem gewollten Neuverankern: sha256sum src/lyxc_bootstrap > src/lyxc_bootstrap.sha256" && \
		    exit 1)

singularity: lic_build_flags lic_secret seed-pruefen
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

# #2954: SBOM der Fremdbestandteile und der CI-Eingaben. Sie wird ERZEUGT,
# nicht gepflegt -- eine handgepflegte Liste waere nach dem zweiten Commit
# falsch. tests/sbom_test.sh erzeugt sie neu und vergleicht; ein neu
# hinzugekommener Fremdbestandteil macht den Test damit rot.
sbom:
	@bash tools/sbom.sh > sbom.json
	@echo "sbom.json geschrieben ($$(python3 -c 'import json;print(len(json.load(open("sbom.json"))["components"]))') Komponenten)"

# ── Tests ─────────────────────────────────────────────────────────────────────

test: lyxc
	@bash tests/run_parallel.sh
# #3535: die langen Differenz- und Zufallslaeufe (Bestand mit "lang:"-Eintraegen,
# 2000 Startwerte). Braucht qemu fuer arm64/riscv64; laeuft bewusst nicht in `test`.
# DIFF_FRIST (Sekunden je Zelle), ZUFALL_VON/ZUFALL_ANZAHL stellen den Lauf ein.
.PHONY: differenz-lang
differenz-lang: lyxc
	@DIFF_LANG=1 $(TESTRUNNER) tests/differenz_bestand_test.sh
	@ZUFALL_LANG=1 $(TESTRUNNER) tests/differenz_zufall_test.sh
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
	@$(TESTRUNNER) tests/run_snapshot_tests.sh

snapshot-update: lyxc
	@$(TESTRUNNER) tests/run_snapshot_tests.sh --update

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

# Portables ZIP fuer Windows, ohne Installer: der Auslieferbaum plus Starter
# (lyxc.cmd/lyxc.ps1) und PORTABEL.txt, in EINEM obersten Ordner
# lyxc-<version>-<backend>. Das Skript prueft anschliessend AM ARCHIV, nicht am
# Baum daneben: unzip -t, MZ-Signatur der entpackten Binary, Starter mit den
# Schaltern --target/--format/--std-path, Zahl der .lyu.
#
# `zip-win64` baut den Baum mit. Wer ihn schon hat (`make dist-win64`), packt
# ihn mit ZIP_NUR_PACKEN=1 in Sekunden, statt ihn neu zu uebersetzen.
zip-win64: lyxc
	@bash tools/build_zip.sh win64

zip-win-arm64: lyxc
	@bash tools/build_zip.sh windows-arm64

zip-windows: lyxc
	@bash tools/build_zip.sh win64 windows-arm64

# Fertiges .deb mit Version und Architektur im Namen. Das Skript füllt den
# Paketbaum (std, data), räumt verwaiste Dateien weg, stempelt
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
	    arm_cm)     z="--target=arm-cm4" ;; \
	    xtensa)     z="--target=esp32" ;; \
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
	cp std/brotli_dict.LICENSE $(SHARE_DST)/brotli_dict.LICENSE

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

# #3681: eigenstaendiger Pruefer: lyxc-capcheck --artifact/--report/--policy.
capcheck: lyxc
	./lyxc src/tools/capcheck/lyxc_capcheck.lyx -I . --std-path=. -o lyxc-capcheck

# ── Keygen (nicht für Endkunden — nur intern verwenden) ──────────────────────

# Baut lyxc-keygen mit dem Seed-Binary (kein lyxc nötig).
# NICHT ins Paket aufnehmen — nur lokal für die Schlüssel-Ausstellung nutzen.
keygen: seed-holen
	$(ULIMIT_VM) $(SEED) src/lyxc_keygen.lyx -I src -o lyxc-keygen

# ── Aufräumen ─────────────────────────────────────────────────────────────────

clean:
	rm -f lyxc lyxc.new lyxc-keygen lyxc-capcheck build/unit_deps.mk build/unit_deps.mk.neu

# Alle uebersetzbaren .lyx-Tests ausserhalb von `make test` (Inventur zu #1004).
# Dauert rund fuenf Minuten und ist deshalb nicht Teil von `make test`.
.PHONY: test-lyx
# Externe Tests: uebersetzen ohne Zugangsdaten pruefen (#1004).
# Ausgefuehrt werden sie nicht — sie brauchen AWS, Cloudflare, Postgres o.ae.
test-external: lyxc
	@echo "=== Externe Tests: Uebersetzbarkeit ==="
	@$(TESTRUNNER) tests/run_external_compile.sh

test-lyx: lyxc
	@$(TESTRUNNER) tests/run_lyx_suite.sh tests/suite-full.txt "Vollsuite"

# Die 268 .lyx-Dateien unter tests/lyx/** mit ihren .expected-Dateien. Der
# Runner dafuer lag seit jeher im Repo, hing aber an keinem Ziel — bemerkt
# wurde das erst, als die Abdeckungspruefung rekursiv suchte (#1112). Bekannt
# rote Eintraege stehen in tests/known-red.txt (#1153); nicht Teil von
# `make test`, weil ein Teil davon Soundkarte oder MySQL braucht.
.PHONY: test-lyx-integration
test-lyx-integration: lyxc
	@$(TESTRUNNER) tests/run_lyx_tests.sh

# #3499/#3506: lange Laeufe, nicht in `make test`; dort laeuft je eine kurze Auswahl.
.PHONY: grenzmatrix-lang erschoepfend-lang
grenzmatrix-lang: lyxc
	@GRENZ_LANG=1 bash tests/grenzmatrix_test.sh
erschoepfend-lang: lyxc
	@ERSCHOEPF_LANG=1 bash tests/erschoepfend_test.sh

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
# Schnellziel fuer den Arbeitszyklus: dieselben Tests, aber nur die zum
# beruehrten Bereich. KEIN Ersatz fuer `make test` -- der Nachweis vor dem PR
# bleibt der vollstaendige Lauf (CLAUDE.md, "Nachweis vor dem PR").
#
# Es faehrt denselben Laeufer und dieselben Listen, nur mit einem Filter:
#
#     make test-schnell FILTER=lyxvision
#     make test-schnell FILTER=krypto
#
# Ohne FILTER laeuft es die Kernsprache ab (tests/suite-core.txt ueber
# run_lyx_suite.sh, der im seriellen Topf steht) plus alle Tests, deren Pfad
# "core" enthaelt -- es ist also auch ohne Argument kein Leerlauf.
#
# Eine eigene Testliste bekommt es ABSICHTLICH nicht: eine zweite Liste wuerde
# von der ersten abdriften, und dann meldete das Schnellziel gruen ueber einen
# Ausschnitt, den niemand nachgezogen hat. Es ist eine Teilmenge der Listen von
# `test`, und tests/schnellziel_teilmenge_test.sh belegt das.
.PHONY: test-schnell
test-schnell: lyxc
	@TEST_FILTER="$(or $(FILTER),core)" bash tests/run_parallel.sh

# #2946: Der Linter lief nirgends -- standardmaessig aus, kein Ziel, kein CI.
# Dieses Ziel macht die Zahlen sichtbar und haengt BEWUSST nicht an `test`
# (Schritt 1 von 4 im Issue): 106 Warnungen allein in src/lyxc.lyx, davon 77
# aus einer Stilregel, waeren als Ziel sofort weggeschaltet und damit
# schlimmer als nichts. Mit WARN_ALL=1 kommen Stil und Mass dazu.
# #3501: Fuzz-Abgleich gegen Python-Referenzen mit vielen Startwerten (langer
# Lauf, nicht Teil von make test; dort laeuft nur der feste Startwert).
FUZZ_SAATEN ?= 200
.PHONY: fuzz-std
fuzz-std: lyxc
	FUZZ_SAATEN=$(FUZZ_SAATEN) bash tests/lyx_units_fuzz_test.sh

.PHONY: lint
lint: lyxc
	@WARN_ALL=$(or $(WARN_ALL),0) bash tools/lint_bestand.sh

# #3496: langer Fuzzlauf ueber Lexer und Parser (nicht Teil von make test).
.PHONY: fuzz-parser
fuzz-parser: lyxc
	@bash tools/fuzz_parser.sh -l -n $(or $(FUZZ_N),20000) -s $(or $(FUZZ_START),1)

# #3505: die volle ABI-Matrix gegen C (x86/arm64/riscv/win64), Laufzeit ueber
# zehn Minuten — darum nicht in `test` (dort nur tests/abi_matrix_test.sh).
# ABI_MATRIX="-z x86 -n 200 -s 7" reicht Optionen durch.
.PHONY: abi-matrix
abi-matrix: lyxc
	@bash tools/abi_matrix.sh $(ABI_MATRIX)

# #3504: Mutationstest am Compiler (lange Laeufe, nicht Teil von `make test`).
# Schalter ueber MUT_ARGS, z. B. MUT_ARGS="-l src/sema.lyx -f _evalConstExpr -j 2".
MUT_ARGS ?= -l src/codegen_x86.lyx -f cg_foldConstRoh -j 2
.PHONY: mutation
mutation: lyxc
	@bash tools/lint_mutation.sh $(MUT_ARGS)

# Lange Laeufe der Testwerkzeuge (#3500, #3509, #3507) -- nicht Teil von `test`.
.PHONY: versionsvergleich-lang
versionsvergleich-lang: lyxc
	@VV_LANG=$(or $(VV_LANG),1) bash tools/versionsvergleich.sh

.PHONY: ressourcen-lang
ressourcen-lang: lyxc
	@RES_ZIELE="x86 arm64 riscv" bash tools/ressourcen.sh

.PHONY: zustand-lang
zustand-lang: lyxc
	@ZUSTAND_SAATEN="$$(seq 1 $(or $(SAATEN),50))" bash tools/zustandstest.sh

.PHONY: zustand-mutation
zustand-mutation: lyxc
	@bash tools/zustand_mutation.sh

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
	@$(TESTRUNNER) tests/lyxos_geraet_2599_test.sh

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

# Metamorphe Tests (#3498): tools/emi.sh ueber tests/differenz und EMI_SEEDS
# Zufallsprogramme (#3465). Langer Lauf, nicht Teil von `make test` (dort nur
# tests/emi_test.sh).
#   make emi            make emi EMI_SEEDS=200 EMI_JOBS=4
EMI_SEEDS ?= 20
.PHONY: emi
emi: lyxc
	bash tools/emi.sh -z $(EMI_SEEDS) tests/differenz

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

# Benchmark-System (Konzept 1.0): python3 -m bench. Kein Download, keine
# Systemeinstellung. LYXC/BASE/CASE/PROFILE/RUN wie in bench/README.md.
LYXC ?= ./lyxc
PROFILE ?= quick
CASE ?= rt.array.u32
bench:
	python3 -m bench run --lyxc $(LYXC) --case $(CASE) --profile $(PROFILE) $(if $(BASE),--base $(BASE))
bench-list:
	python3 -m bench list
bench-doctor:
	python3 -m bench doctor --lyxc $(LYXC)
bench-report:
	python3 -m bench report $(RUN)
