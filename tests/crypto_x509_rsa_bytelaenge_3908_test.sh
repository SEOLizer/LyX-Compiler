#!/usr/bin/env bash
# tests/crypto_x509_rsa_bytelaenge_3908_test.sh — #3908/#4053: X.509-Signaturpruefung
# mit RSA-Modulus, dessen Byteanzahl kein Vielfaches von 8 ist (1032 und 2040 Bit),
# PKCS#1 v1.5 (Blatt unter CA) und PSS (selbstsigniert), je mit gekippter Signatur.
# x509 prueft nur und hat keinen eigenen RSA-Signaturpuffer. Wegwerf-Zertifikate
# (openssl erzeugt), damit der Lauf ohne openssl auskommt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FEHLER=0
base64 -d > "$TMP/ca1032.der" <<'B64'
MIICCDCCAXCgAwIBAgIUAzHxJzqz1xDZwQ0cYWKw/ETcUbYwDQYJKoZIhvcNAQELBQAwDTELMAkG
A1UEAwwCQ0EwHhcNMjYxMjI1MDc1NzA2WhcNMzUwMzEzMDc1NzA2WjANMQswCQYDVQQDDAJDQTCB
oDANBgkqhkiG9w0BAQEFAAOBjgAwgYoCgYIAtZlMCgVVhxAdggeOHxKdefnKQ3tJpKenp2sE8TCI
7+BqeLpJ8w4L4rb+KxEkkM4odkrC/7AfR0xxICfdeKiwb7QQ4Yl9VoXy0YklX5ao7gVLSNWB0W1v
db/bEIKFJgn2a/SrsdUwQIFbPnnaKWzidYMv+2K1QISG8SPqPEEIGVXBAgMBAAGjYzBhMB0GA1Ud
DgQWBBQK+6VUm9yIoyHcSxM0pNwTCpjFaTAfBgNVHSMEGDAWgBQK+6VUm9yIoyHcSxM0pNwTCpjF
aTAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwICBDANBgkqhkiG9w0BAQsFAAOBggBGs6J5
nmZY1QOCojpxpxLFSTotrAcStLx4Pp6dO4q38cuoM5gADGAocSZ3NzLcUpwa5JR44VgEAQuayB1b
DGA36a4DgGc807LItksSmItiyab5gn1IBDBraQKH7gTlJL54b4T0EFXNfyFXWuG/a0z7CYAOZ3GO
FmXt//ruQahu8TY=
B64
base64 -d > "$TMP/l1032.der" <<'B64'
MIICWTCCAcGgAwIBAgIBBzANBgkqhkiG9w0BAQsFADANMQswCQYDVQQDDAJDQTAeFw0yNjEyMjUw
NzU3MDdaFw0zMjA2MTYwNzU3MDdaMA8xDTALBgNVBAMMBGxlYWYwggEiMA0GCSqGSIb3DQEBAQUA
A4IBDwAwggEKAoIBAQDgnquH2khOErwPVDpy209R1JcqUtjGebDx6oZb+0K3PDJccMlzV06OxbE4
w6luCezgh2sh+jqZAZ/mg3Ojb5sEQTyaRfnPLABf83+0FMBvFaoeVCfrNz0KTWJhhlEMeJvJKxYE
6ZTzFRAhPFnZHH1T+0GXmrM/j/yF5GhZ5XACgxkBRcdCdlCZzfyp2NZkemLpplub1asM5T/EyLRz
64cYuBJzAI+Bh+bi6dQWMgN+rWjDRAk1ICkZEch2kE+K0Kj2r1RmINWmv7vyFGVoKchFgW585VHB
cioxDj7CtJLLxIV7zEXqkr4DyPDFkyMMaBsHyHTlcWV3411WfIU3gnXnAgMBAAGjQjBAMB0GA1Ud
DgQWBBSqwOGqaFUYad95I4NE0BDlktNpQTAfBgNVHSMEGDAWgBQK+6VUm9yIoyHcSxM0pNwTCpjF
aTANBgkqhkiG9w0BAQsFAAOBggBUkL93XDRsA0v0SJmo2EkRTbMbNy0j1+na0YuLAPJ5K22mA5kj
wqFqsV/KLw9IJTHDL8RLErUpaD/cbsIBMN1sWaPKfjlnUbVDQNtNakp5aCxfINy4XA4eVAdFh1wc
61yKbm38dB5nzWcqKvKxiuWPLc/1jvt4wYQPH4eDSzgtQDQ=
B64
base64 -d > "$TMP/p1032.der" <<'B64'
MIICYjCCAZagAwIBAgIUWQkYhKaeiU3uWrWdShdduJzEwq0wQQYJKoZIhvcNAQEKMDSgDzANBglg
hkgBZQMEAgEFAKEcMBoGCSqGSIb3DQEBCDANBglghkgBZQMEAgEFAKIDAgEgMA4xDDAKBgNVBAMM
A3BzczAeFw0yNjEyMjUwNzU3MDdaFw0yNzA0MDQwNzU3MDdaMA4xDDAKBgNVBAMMA3BzczCBoDAN
BgkqhkiG9w0BAQEFAAOBjgAwgYoCgYIAtZlMCgVVhxAdggeOHxKdefnKQ3tJpKenp2sE8TCI7+Bq
eLpJ8w4L4rb+KxEkkM4odkrC/7AfR0xxICfdeKiwb7QQ4Yl9VoXy0YklX5ao7gVLSNWB0W1vdb/b
EIKFJgn2a/SrsdUwQIFbPnnaKWzidYMv+2K1QISG8SPqPEEIGVXBAgMBAAGjUzBRMB0GA1UdDgQW
BBQK+6VUm9yIoyHcSxM0pNwTCpjFaTAfBgNVHSMEGDAWgBQK+6VUm9yIoyHcSxM0pNwTCpjFaTAP
BgNVHRMBAf8EBTADAQH/MEEGCSqGSIb3DQEBCjA0oA8wDQYJYIZIAWUDBAIBBQChHDAaBgkqhkiG
9w0BAQgwDQYJYIZIAWUDBAIBBQCiAwIBIAOBggAWMNg2biLKsy2PRKr+hz1y/+n5uaQ0X8m+QaGI
Lnl65haQK17ezx7RUCy6qt0htsBz8AJr60WPIMn3YNM4zNGctbospV3SKujhO6AH1SN8f4e3Fgef
kKa48pHznDRdk/mzbDduYz9tyyTMzcx50mwVPDzqxIAEkNaFGHTDFHK457k=
B64
base64 -d > "$TMP/ca2040.der" <<'B64'
MIIDCTCCAfKgAwIBAgIULMr1bXbMVBybS2K0ojlE2BpmAAMwDQYJKoZIhvcNAQELBQAwDTELMAkG
A1UEAwwCQ0EwHhcNMjYxMjI1MDc1NzA4WhcNMzUwMzEzMDc1NzA4WjANMQswCQYDVQQDDAJDQTCC
ASEwDQYJKoZIhvcNAQEBBQADggEOADCCAQkCggEAAOOGWb/09dxoQvqp3YpLkNLyweQ7vFaKhXyk
CLIvMz5rBbSgYhE7TpDpxZOdk8jm1fRTgMPb8WpfUp3Bykq/SVufpjIfWZ7E2hUFNcCObskusa7D
CAPksZuhHmjI6ELYL/T7zbvqfeLOQ7M+m1sX2Ngl7Ds0ky6/RJU+7rJ1jFADF8EJDk3AOfgwRGh7
g23AWs6vLOMa7wUl19NdlmYF0zOb+zypKuzHDqQzIExfKMyu30qVhmgnt5qqZfl4yq9d1v0rXmjQ
5BtZRPtmZp5Ol4Hccqwe9TfuSxsxrP9OlaD4z99ozcQDCnp+3bwAPua2iMCmCgTXL2QVqumwkTJ5
cwIDAQABo2MwYTAdBgNVHQ4EFgQU7qBv3RBiuwSrYwfPfzTRu0QXsNAwHwYDVR0jBBgwFoAU7qBv
3RBiuwSrYwfPfzTRu0QXsNAwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCAgQwDQYJKoZI
hvcNAQELBQADggEAAN5/9XU2IkD4vev5d8sPEiUi+K9+xp64dRtA95XPAfwZ+U/ezDp/v6F9jWde
LT9kGOxwTxlNWGeCxCFMxFsclIUjXw8iERUPkiayS+IplIDdm+6gxoTYsYb/qmHz0KY0LdjTCd0U
XcTFP2ZETGD8AqYYeELt/Lj4ScLcNqYCGhRMlUY5wd97QgRWt4x5rxf2oT8vTb8p+slqc2i9uRcF
+4bSUa0LZQRifkfPx90i4vUZiDSk41Y1yQlRDleDcj8S7SyyMJvqaL2zsT0zBxQWG5EY3uEwc5BP
mpRuUsn2nlT0T6WlWnUY2UV8fboQYL2tt6WNTIXCBb4s6dKyst/8TQ==
B64
base64 -d > "$TMP/l2040.der" <<'B64'
MIIC2DCCAcGgAwIBAgIBBzANBgkqhkiG9w0BAQsFADANMQswCQYDVQQDDAJDQTAeFw0yNjEyMjUw
NzU3MDhaFw0zMjA2MTYwNzU3MDhaMA8xDTALBgNVBAMMBGxlYWYwggEiMA0GCSqGSIb3DQEBAQUA
A4IBDwAwggEKAoIBAQDT0qNZfEawkY+wnaw4u6yKooMJuxCo45XHh6JQ6IW9FEbtlh3tO+SlNXQw
tKHvZhUoX6THdDc9/Vyz06y65HQ4svbzhAoZdAuFqIyTZX3a1APRA4XYKCA1IGbkD5D/blBihzEB
nNEvxLgYUR3DUbhUUVrpTxeYKo/EMsNZkXjgJ4e9LQVozYpHwVcLHntSUV/SilFmti0vLwpLYFj+
2aStMuVaFD1Tc4waj8aLeLzY5f7hleiGOKycY7PPCSeOhqwMUikgxiGXkeu7ARTkiFzWR6DAiLqS
pQYlOICVOGdbpnK0eK+34cPOPLjm9B5b5kWNOR3yAVbHcSFt1oO7NlIBAgMBAAGjQjBAMB0GA1Ud
DgQWBBSW1pEKDjvkAV9Op9MU85lXm3oHIzAfBgNVHSMEGDAWgBTuoG/dEGK7BKtjB89/NNG7RBew
0DANBgkqhkiG9w0BAQsFAAOCAQAAj/u81MYjk+m7ePHcOWmf651AlDxHHVqDqAwFJKrinl/A9z4w
MBNmdqQG7FaaRuYZJkvusTwE6NA5wKSYf3ne268lc/ejJeCZtGAFbn2y+QYfNpnn/5fvPV7i0eZH
fccwwIcsWj+pYQBnZ/TwKfIiaI03u9EpGw3CDB4exKcM+th38h3ac8X9dGSevCcgbcUr2HhCYGkF
9zS1yzc8EZAd812FUUGAdMUSe04TVhDhi1d4waWxkLU/liA6+2UjBQzJfg373zg0JX3GJGgCMPg2
gpFPMZgOO41aOPfecVf+JBk6jfU7dhVgjztGKks79X+cDuW01gvVQJiBukVXFVa7
B64
base64 -d > "$TMP/p2040.der" <<'B64'
MIIDYzCCAhigAwIBAgIUf64zCSFTN6vTCQBqkWvHIvwcWk8wQQYJKoZIhvcNAQEKMDSgDzANBglg
hkgBZQMEAgEFAKEcMBoGCSqGSIb3DQEBCDANBglghkgBZQMEAgEFAKIDAgEgMA4xDDAKBgNVBAMM
A3BzczAeFw0yNjEyMjUwNzU3MDlaFw0yNzA0MDQwNzU3MDlaMA4xDDAKBgNVBAMMA3BzczCCASEw
DQYJKoZIhvcNAQEBBQADggEOADCCAQkCggEAAOOGWb/09dxoQvqp3YpLkNLyweQ7vFaKhXykCLIv
Mz5rBbSgYhE7TpDpxZOdk8jm1fRTgMPb8WpfUp3Bykq/SVufpjIfWZ7E2hUFNcCObskusa7DCAPk
sZuhHmjI6ELYL/T7zbvqfeLOQ7M+m1sX2Ngl7Ds0ky6/RJU+7rJ1jFADF8EJDk3AOfgwRGh7g23A
Ws6vLOMa7wUl19NdlmYF0zOb+zypKuzHDqQzIExfKMyu30qVhmgnt5qqZfl4yq9d1v0rXmjQ5BtZ
RPtmZp5Ol4Hccqwe9TfuSxsxrP9OlaD4z99ozcQDCnp+3bwAPua2iMCmCgTXL2QVqumwkTJ5cwID
AQABo1MwUTAdBgNVHQ4EFgQU7qBv3RBiuwSrYwfPfzTRu0QXsNAwHwYDVR0jBBgwFoAU7qBv3RBi
uwSrYwfPfzTRu0QXsNAwDwYDVR0TAQH/BAUwAwEB/zBBBgkqhkiG9w0BAQowNKAPMA0GCWCGSAFl
AwQCAQUAoRwwGgYJKoZIhvcNAQEIMA0GCWCGSAFlAwQCAQUAogMCASADggEAAIv++Ey61Jm7KdES
kHpuL2IWRunabm43VsygwD3xIJDJWFx43S7pn/zfpKD5DaJsxUYNT89aylamXrzBoEcV7NJpyT6b
7FgObnoiH7V/v4RruDozXZtSM+DSSFCvzIAoNKAbQxssdhrb1SInYvONYpXe+tveW/GHSIv4HbzV
fJpe4xESmaVZAkIEUHAjvVyAxOF4oT8qXo26PBkUac/DfP7H0A7ePmeH4AZ4epEHAKRVi42szNGk
ciB+x68uZMP/f2mUNdkKRM1q0FGrlZWXKY0skgPEHe0UMXtjU3eL0gShWQAYCmsEH+ongvx/EWFr
UlytIZkDnp+tVk6ae5VCvw==
B64
cat > "$TMP/v.lyx" <<'L'
import std.alloc;
import std.io;
import std.crypto.x509;
fn lade(p: pchar, rec: int64): int64 {
  var f: int64 := open(p, 0, 0); if (f < 0) { return 0; }
  var b: int64 := alloc(8192); var n: int64 := read(f, b as pchar, 8192); close(f);
  return X509Lies(b, n, rec) as int64;
}
fn main(argc: int64, argv: pchar): int64 {
  var c: int64 := alloc(X509Groesse()); var l: int64 := alloc(X509Groesse()); var s: int64 := alloc(X509Groesse());
  var a: int64 := lade(peek64(argv as int64 + 8) as pchar, c);
  var b: int64 := lade(peek64(argv as int64 + 16) as pchar, l);
  var d: int64 := lade(peek64(argv as int64 + 24) as pchar, s);
  PrintInt(a); PrintInt(b); PrintInt(d);
  PrintStr(" kette="c); PrintInt(X509PruefeSignatur(l, c));
  PrintStr(" pss="c); PrintInt(X509SigAlg(s)); PrintStr("/"c); PrintInt(X509PruefeSignatur(s, s));
  var q: int64 := X509Der(l) + X509SigPos(l) + X509SigLen(l) - 1; poke8(q, peek8(q) ^ 1);
  PrintStr(" gekippt="c); PrintInt(X509PruefeSignatur(l, c)); var r: int64 := X509Der(s) + X509SigPos(s) + X509SigLen(s) - 1; poke8(r, peek8(r) ^ 1);
  PrintStr("/"c); PrintInt(X509PruefeSignatur(s, s)); PrintStr("\n"c);
  return 0;
}
L
"$LYXC" "$TMP/v.lyx" --std-path="$ROOT" -o "$TMP/v" > "$TMP/v.log" 2>&1 || { grep -i error "$TMP/v.log" | head -4; echo "FAIL: uebersetzt nicht"; exit 1; }
soll="111 kette=0 pss=6/0 gekippt=5/5"
for b in 1032 2040; do
  ist="$(ulimit -v 3000000; timeout 60 "$TMP/v" "$TMP/ca$b.der" "$TMP/l$b.der" "$TMP/p$b.der" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && [ "$ist" = "$soll" ] && echo "PASS x509 RSA-$b" || { echo "FAIL x509 RSA-$b: rc=$rc '$ist' statt '$soll'"; FEHLER=1; }
done
exit $FEHLER
