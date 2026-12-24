#!/usr/bin/env python3
"""Fuehrt ein xtensa-Abbild (nach xtensa_huelle.py) unter qemu-xtensa aus und
gibt aus, was es an die UART (0x60000000) schreibt (#4026).

qemu-user kann die Adresse nicht einblenden. Jeder Schreibzugriff haelt deshalb
als SIGSEGV im gdbstub: Zeichen aus a4 lesen, den 3-Byte-Befehl S8I
ueberspringen, weiterlaufen. Dieselbe Registerbelegung wie
xt_emitPrintStrHelper in src/backend/xtensa.lyx.

Aufruf: xtensa_uart.py <qemu-xtensa> <abbild>; rc = rc des Programms.
"""
import os, socket, struct, subprocess, sys, tempfile, time


def main(qemu, abbild):
    pfad = os.path.join(tempfile.mkdtemp(), "gdb")
    proc = subprocess.Popen([qemu, "-g", pfad, abbild], stdout=subprocess.DEVNULL)
    s = socket.socket(socket.AF_UNIX)
    for _ in range(200):
        try:
            s.connect(pfad)
            break
        except OSError:
            time.sleep(0.05)
    s.settimeout(30)
    puffer = b""

    def lies():
        nonlocal puffer
        while True:
            a = puffer.find(b"$")
            e = puffer.find(b"#", a + 1)
            if a >= 0 and e >= 0 and len(puffer) >= e + 3:
                p, puffer = puffer[a + 1:e], puffer[e + 3:]
                s.sendall(b"+")
                return p.decode()
            d = s.recv(65536)
            if not d:
                return ""
            puffer += d

    def frag(cmd):
        s.sendall(b"$%s#%02x" % (cmd.encode(), sum(cmd.encode()) & 255))
        return lies()

    aus = bytearray()
    rc = 125
    try:
        while True:
            halt = frag("c")
            if halt.startswith("W"):
                rc = int(halt[1:3], 16)
                break
            if not halt.startswith(("T0b", "S0b")):
                rc = 128 + int(halt[1:3] or "0", 16)
                break
            regs = frag("g")
            wort = lambda i: struct.unpack("<I", bytes.fromhex(regs[i * 8:i * 8 + 8]))[0]
            pc, a3, a4 = wort(0), wort(4), wort(5)
            if a3 != 0x60000000:
                rc = 139
                break
            aus.append(a4 & 255)
            frag("P0=" + struct.pack("<I", pc + 3).hex())
    finally:
        proc.kill()
        proc.wait()
        os.unlink(pfad) if os.path.exists(pfad) else None
        os.rmdir(os.path.dirname(pfad))
    sys.stdout.buffer.write(bytes(aus))
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
