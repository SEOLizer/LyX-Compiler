# #3324: Gegenstelle zu symlink.lyx -- Windows selbst legt Links an und liest
# die des Programms, damit sich symlink und readlink nicht gegenseitig bestaetigen.
param([string]$dir)
$ErrorActionPreference = 'Continue'   # jede Pruefung meldet selbst
$w = New-Item -ItemType Directory -Force (Join-Path $dir 'ls')
Set-Location $w
Set-Content -NoNewline ziel.txt 'inhalt'
$null = New-Item -ItemType Directory ordner
Set-Content -NoNewline ordner\drin.txt 'drin'
$null = New-Item -ItemType SymbolicLink -Path ps_rel -Target ziel.txt
$null = New-Item -ItemType SymbolicLink -Path ps_abs -Target (Join-Path $w 'ziel.txt')
$abs = (Join-Path $w 'ziel.txt') -replace '\\', '/'
$soll = @"
symlink l_datei rc=0
symlink l_ordner rc=0
symlink l_fehlt rc=0
symlink ordner/l_oben rc=0
l_datei n=8 -> ziel.txt link
l_ordner n=6 -> ordner link
l_fehlt n=5 -> fehlt link
ordner/l_oben n=11 -> ../ziel.txt link
ps_rel n=8 -> ziel.txt link
ps_abs n=$($abs.Length) -> $abs link
ziel.txt n=-1
gibtsnicht n=-1
"@ -replace "`r", ""
$ist = ((& (Join-Path $dir 'symlink.exe')) -join "`n")
$fehler = 0
function pruefe($name, $ok) { if ($ok) { Write-Host "PASS $name" } else { Write-Host "FAIL $name"; $script:fehler++ } }
pruefe "Programmausgabe, rc=$LASTEXITCODE" ($LASTEXITCODE -eq 0 -and $ist -ceq $soll)
Write-Host "--- ist"; Write-Host $ist
Write-Host '--- DIAG'; cmd /c 'dir /a . ordner'; foreach ($x in 'l_datei','ps_rel','ordner\l_oben','l_ordner') { "== $x"; fsutil reparsepoint query $x; cmd /c "type $x" 2>&1 }
pruefe 'Windows liest l_datei'  ((Get-Content -Raw l_datei) -ceq 'inhalt')
pruefe 'Windows liest l_oben'   ((Get-Content -Raw ordner\l_oben) -ceq 'inhalt')
pruefe 'l_ordner ist Verzeichnis-Link' ([bool]((Get-Item l_ordner -Force).Attributes -band [IO.FileAttributes]::Directory) -and (Get-Content -Raw l_ordner\drin.txt) -ceq 'drin')
pruefe 'l_datei ist SymbolicLink' ((Get-Item l_datei -Force).LinkType -eq 'SymbolicLink')
pruefe 'l_fehlt zeigt auf fehlt' ("$((Get-Item l_fehlt -Force).Target)" -ceq 'fehlt')
if ($fehler) { exit 1 }
