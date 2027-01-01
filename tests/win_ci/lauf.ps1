# Faehrt die gebauten .exe auf echtem Windows: Ausgabe (ohne CR) gegen die
# .out-Datei, Exit-Code gegen die Erwartung, NTSTATUS in Hex (#4192).
# Aufruf: lauf.ps1 -dir <ordner> -faelle name=rc,name=rc
param([string]$dir, [string[]]$faelle)
$fehler = 0
foreach ($f in $faelle) {
  $name, $rc = $f -split '='
  $p = Start-Process -FilePath (Join-Path $dir "$name.exe") -NoNewWindow -PassThru -WorkingDirectory $dir `
       -RedirectStandardOutput "$dir\$name.ist" -RedirectStandardError "$dir\$name.err"
  $null = $p.Handle   # sonst bleibt ExitCode leer
  if (-not $p.WaitForExit(120000)) { $p.Kill(); Write-Host "FAIL $name haengt"; $fehler++; continue }
  $ist  = ([string](Get-Content -Raw "$dir\$name.ist")) -replace "`r", ""
  $soll = ([string](Get-Content -Raw (Join-Path $dir "$name.out"))) -replace "`r", ""
  if ($p.ExitCode -eq [int]$rc -and $ist -ceq $soll) {
    Write-Host ("PASS {0} rc={1} ({2} Zeichen Ausgabe)" -f $name, $p.ExitCode, $ist.Length)
  } else {
    Write-Host ("FAIL {0} rc={1} (0x{1:X8}), erwartet {2}" -f $name, $p.ExitCode, $rc)
    Write-Host "--- ist"; Write-Host $ist; Write-Host "--- soll"; Write-Host $soll
    $fehler++
  }
}
if ($fehler) { exit 1 }
