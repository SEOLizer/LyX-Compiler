# #3324: RDTSC-Rueckfall des Stack-Canary auf echtem Windows. Die Runner-CPU hat
# RDRAND, deshalb loescht cdb CPUID.1:ECX[30] im UNVERAENDERTEN Programm direkt
# vor dem `bt ecx, 30` -- das Programm sieht eine CPU ohne RDRAND.
# Nicht belegt damit: das Verhalten auf echter Hardware ohne RDRAND.
param([string]$dir)
Set-Location $dir
$exe = Join-Path $dir 'canary.exe'
$b = [IO.File]::ReadAllBytes($exe)
$pe = [BitConverter]::ToInt32($b, 0x3c)
$sec = $pe + 24 + [BitConverter]::ToUInt16($b, $pe + 20)   # erste Sektion: .text
$va = [BitConverter]::ToInt32($b, $sec + 12); $raw = [BitConverter]::ToInt32($b, $sec + 20)
$hex = [BitConverter]::ToString($b)
# bt ecx,30; jnc; rdrand rax; jc; rdtsc; shl rdx,32; or rax,rdx; xor rax,rsp; mov [rip+d],rax
$muster = '0F-BA-E1-1E-73-06-48-0F-C7-F0-72-0C-0F-31-48-C1-E2-20-48-09-D0-48-31-E0-48-89-05'
$i = $hex.IndexOf($muster)
if ($i -lt 0 -or $hex.IndexOf($muster, $i + 1) -ge 0) { Write-Host "FAIL Muster nicht genau einmal im Erzeugnis"; exit 1 }
$off = $i / 3
$bt = $off - $raw + $va
$canary = $bt + 31 + [BitConverter]::ToInt32($b, $off + 27)
$cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"
if (-not (Test-Path $cdb)) { Write-Host "FAIL cdb fehlt: $cdb"; exit 1 }
function lauf([string]$maske) {
  $skript = @(
    ('bu canary+0x{0:x} "{1}g"' -f $bt, $maske),
    ('bu canary+0x{0:x} ".echo PFAD-RDRAND; g"' -f ($bt + 6)),
    ('bu canary+0x{0:x} ".echo PFAD-RDTSC; g"' -f ($bt + 12)),
    ('bu canary+0x{0:x} "dq canary+0x{1:x} L1; g"' -f ($bt + 31), $canary),
    'g', 'q')
  Set-Content cdb.txt $skript
  return ((& $cdb -cf cdb.txt $exe 2>&1) -join "`n")
}
$fehler = 0
function pruefe($name, $ok) { if ($ok) { Write-Host "PASS $name" } else { Write-Host "FAIL $name"; $script:fehler++ } }
function wert($a) { if ($a -match '(?m)^[0-9a-f`]{17}\s+([0-9a-f`]{17})\s*$') { return $Matches[1] -replace '`', '' }; return '' }
$k = lauf ''
pruefe 'Gegenprobe ohne Maske nimmt RDRAND' ($k -match '(?m)^PFAD-RDRAND' -and $k -notmatch '(?m)^PFAD-RDTSC')
$a = lauf 'r ecx=@ecx&0xbfffffff; '
$c = lauf 'r ecx=@ecx&0xbfffffff; '
pruefe 'maskiert: RDTSC-Rueckfall laeuft' ($a -match '(?m)^PFAD-RDTSC' -and $a -notmatch '(?m)^PFAD-RDRAND')
$wa = wert $a; $wc = wert $c
Write-Host "Canary Lauf 1: $wa  Lauf 2: $wc"
pruefe 'Canary ist nicht null und je Lauf anders' ($wa -match '[1-9a-f]' -and $wc -match '[1-9a-f]' -and $wa -ne $wc)
pruefe 'Ueberlauf wird mit RDTSC-Canary erkannt' ($a -match 'stack smashing detected' -and $a -notmatch '(?m)^zurueck')
if ($fehler) { Write-Host $a; exit 1 }

exit 0   # sonst reicht pwsh den Exit-Code des Pruefprogramms unter cdb durch
