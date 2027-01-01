foreach ($f in Get-ChildItem diag\*.exe) {
  try { $p = Start-Process -FilePath $f.FullName -NoNewWindow -PassThru -ErrorAction Stop; $null=$p.Handle; $null=$p.WaitForExit(20000); "{0} 0x{1:X8}" -f $f.Name, $p.ExitCode } catch { "{0} EXC {1}" -f $f.Name, $_.Exception.Message }
}
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
Set-Content ref.c 'int main(void){return 7;}'
cmd /c "`"$vs\VC\Auxiliary\Build\vcvarsarm64.bat`" >nul && cl /nologo ref.c >nul && dumpbin /headers ref.exe && dumpbin /headers diag\v0.exe"
