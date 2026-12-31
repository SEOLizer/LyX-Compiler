#!/usr/bin/env bash
# tools/sbom.sh — erzeugt sbom.json (#2954).
#
# Lyx-Units und Shell-Werkzeuge sind Eigenbestand und stehen NICHT in der SBOM;
# eingetragen sind die FREMDbestandteile und die Eingaben der CI-Laeufe. Die
# Angaben werden am Baum GEMESSEN (Pruefsummen, Fassungen aus den Dateien, in
# denen sie wirklich stehen), nicht gepflegt -- eine handgepflegte Liste waere
# nach dem zweiten Commit falsch.
#
# Aufruf:
#   bash tools/sbom.sh            # nach stdout
#   make sbom                     # schreibt sbom.json
#
# Geprueft wird die Liste von tests/sbom_test.sh: sie erzeugt sie neu und
# vergleicht. Eine SBOM, die nur erzeugt und nie verglichen wird, ist ein
# Vorhandenseins-Nachweis.

set -u
cd "$(cd "$(dirname "$0")/.." && pwd)" || exit 1

python3 - <<'PY'
import hashlib, json, os, re, subprocess

def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 16), b''):
            h.update(b)
    return h.hexdigest()

def getrackt(muster):
    out = subprocess.run(['git', 'ls-files', muster], capture_output=True, text=True).stdout
    return [p for p in out.split('\n') if p]

komponenten = []

def komp(typ, name, version, quelle, lizenz=None, datei=None, anmerkung=None, summe=None):
    k = {'type': typ, 'name': name, 'version': version, 'purl_or_source': quelle}
    if lizenz:   k['licenses'] = lizenz
    if datei:
        k['file'] = datei
        k['hashes'] = [{'alg': 'SHA-256', 'content': summe or sha256(datei)}]
    if anmerkung: k['note'] = anmerkung
    komponenten.append(k)

# ── Daten im Baum ──────────────────────────────────────────────────────────
if os.path.exists('share/pci.ids'):
    ver = 'unbekannt'
    with open('share/pci.ids', encoding='utf-8', errors='replace') as f:
        for zeile in f:
            m = re.match(r'#\s*Version:\s*(\S+)', zeile)
            if m:
                ver = m.group(1); break
    komp('data', 'pci.ids', ver, 'https://pci-ids.ucw.cz/',
         ['GPL-2.0-or-later', 'BSD-3-Clause'], 'share/pci.ids',
         'Lizenz und Herkunft stehen in share/pci.ids.LICENSE und werden vom '
         'Makefile neben den Daten ausgeliefert.')

# ── Fremde Binaerdateien im Baum ───────────────────────────────────────────
for p in getrackt('*.jar'):
    ver = 'unbekannt'
    props = os.path.join(os.path.dirname(p), 'gradle-wrapper.properties')
    if os.path.exists(props):
        m = re.search(r'gradle-([0-9.]+)-', open(props, encoding='utf-8').read())
        if m: ver = m.group(1)
    komp('library', os.path.basename(p), ver, 'https://services.gradle.org/distributions/',
         ['Apache-2.0'], p, 'Gradle-Wrapper des IDE-Plugins; nicht im Lauf (#2957, Zustand 2).')

# ── Werkzeugketten der Nebenbestaende (aus ihren Dateien gelesen) ─────────
gradle_kts = 'jetbrains-aurum-plugin/build.gradle.kts'
if os.path.exists(gradle_kts):
    t = open(gradle_kts, encoding='utf-8').read()
    for muster, name, quelle, lic in (
        (r'kotlin\("jvm"\)\s+version\s+"([^"]+)"', 'kotlin-jvm-plugin', 'https://kotlinlang.org/', 'Apache-2.0'),
        (r'id\("org\.jetbrains\.intellij\.platform"\)\s+version\s+"([^"]+)"', 'intellij-platform-gradle-plugin', 'https://github.com/JetBrains/intellij-platform-gradle-plugin', 'Apache-2.0'),
        (r'intellijIdea\("([^"]+)"\)', 'intellij-idea', 'https://www.jetbrains.com/idea/', 'proprietaer'),
    ):
        m = re.search(muster, t)
        if m:
            komp('framework' if 'idea' in name else 'library', name, m.group(1), quelle, [lic],
                 anmerkung='Baut das IDE-Plugin; keine CI-Gruppe faehrt es (#2957).')

# ── Eingaben der CI-Laeufe ────────────────────────────────────────────────
ci = '.github/workflows/ci.yml'
if os.path.exists(ci):
    t = open(ci, encoding='utf-8').read()
    m = re.search(r'runs-on:\s*(\S+)', t)
    if m:
        komp('platform', 'github-runner-image', m.group(1), 'https://github.com/actions/runner-images',
             ['MIT'], anmerkung='Liefert python3, postgresql, qemu und gcc der Laeufe.')
    # dict.fromkeys: dieselbe Action in zwei Jobs ist EINE Komponente.
    for name, sha, tag in dict.fromkeys(re.findall(r'uses:\s*([^@\s]+)@([0-9a-f]{40})\s*#\s*(\S+)', t)):
        komp('application', name, tag, f'https://github.com/{name}/tree/{sha}', ['MIT'],
             anmerkung=f'Auf Commit-SHA gepinnt: {sha}')
    for mo in re.finditer(r'uses:\s*([^@\s]+)@(?!\s*[0-9a-f]{40})(\S+)', t):
        komp('application', mo.group(1), mo.group(2), f'https://github.com/{mo.group(1)}',
             ['MIT'], anmerkung='NICHT auf Commit-SHA gepinnt -- ein verschobener Tag aendert den Lauf.')

# Lizenz und Zweck je Python-Eingabe. Bis 1.3.2F stand hier EIN Satz fuer
# JEDE Zeile aus requirements-ci.txt: Lizenz BSD-3-Clause und die Anmerkung
# "Referenz der Messung in tests/lyx_units_fuzz_test.sh (#1933)". Das war
# richtig, solange nur numpy und scipy dort standen, und wurde mit dem ersten
# weiteren Paket zur Falschaussage -- jaxlib steht unter Apache-2.0 und hat mit
# dem Fuzz-Test nichts zu tun. Eine SBOM, die eine falsche Lizenz nennt, ist
# schaedlicher als eine, die keine nennt.
#
# Ein unbekanntes Paket bekommt deshalb NOASSERTION und einen Hinweis, statt
# still die Angaben des Nachbarn zu erben; tests/sbom_test.sh wird dadurch rot,
# und wer ein Paket aufnimmt, traegt es hier ein.
PY_ANGABEN = {
    'numpy': (['BSD-3-Clause'],
              'Referenz der Messung in tests/lyx_units_fuzz_test.sh (#1933).'),
    'scipy': (['BSD-3-Clause'],
              'Zweite, unabhaengige Referenz neben numpy in '
              'tests/lyx_units_fuzz_test.sh (#1933).'),
    'jaxlib': (['Apache-2.0'],
               'Traegt den MLIR/StableHLO-Leser (_stablehlo.so) fuer die externe '
               'Syntaxabnahme in tests/lib/stablehlo_abnahme.py (#2808).'),
}

req = 'requirements-ci.txt'
if os.path.exists(req):
    for zeile in open(req, encoding='utf-8'):
        zeile = zeile.strip()
        if not zeile or zeile.startswith('#'):
            continue
        name, _, ver = zeile.partition('==')
        lizenz, zweck = PY_ANGABEN.get(
            name, (['NOASSERTION'], 'Zweck in requirements-ci.txt nachlesen -- '
                                    'dieses Paket steht noch nicht in PY_ANGABEN.'))
        komp('library', name, ver or 'nicht festgeschrieben',
             f'https://pypi.org/project/{name}/',
             lizenz,
             anmerkung=zweck + ' Hashes fehlen noch, siehe requirements-ci.txt.')

# ── Vertrauensanker ───────────────────────────────────────────────────────
# #3618: das Binary liegt nicht im Baum -- die Summe kommt aus der .sha256.
if os.path.exists('src/lyxc_bootstrap.sha256'):
    komp('application', 'lyxc_bootstrap', 'Fixpunkt des aktuellen Quellstands',
         'docs/BOOTSTRAP.md', ['LPCL'], 'src/lyxc_bootstrap',
         'Eigenbestand, aber im Checkout nicht nachfahrbar erzeugt: Stage 1 liegt '
         'im getrennten Bestand lyx-pascal (#2955). Deshalb hier gefuehrt. Bezug als '
         'GitHub-Release-Asset (tools/seed_holen.sh, #3618).',
         summe=open('src/lyxc_bootstrap.sha256').read().split()[0])

sbom = {
    'bomFormat': 'CycloneDX',
    'specVersion': '1.5',
    'version': 1,
    'metadata': {
        'component': {'type': 'application', 'name': 'lyxc', 'version': 'siehe VERSION im Makefile'},
        'note': 'Erzeugt von tools/sbom.sh. Eigenbestand (Lyx-Units, Shell-Werkzeuge) '
                'steht nicht darin; eingetragen sind Fremdbestandteile und die Eingaben '
                'der CI-Laeufe. Ohne Zeitstempel, damit zwei Laeufe am gleichen Baum '
                'dieselbe Datei erzeugen und der Vergleich in tests/sbom_test.sh moeglich ist.',
    },
    'components': komponenten,
}
print(json.dumps(sbom, indent=2, ensure_ascii=False, sort_keys=False))
PY
