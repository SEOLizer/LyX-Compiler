#!/usr/bin/env python3
# Testhilfe (#3509): startet ein Programm unter ptrace, haelt es beim Ende an und
# meldet "rc=<n> vmpeak=<KiB> vmhwm=<KiB> fds=<n>". So zaehlen auch Spitzen und
# offene Deskriptoren, die es nach dem Ende nicht mehr gibt.
# Unter qemu wird der Emulator gemessen; fuer das Wachstum n -> 10n reicht das.
import ctypes, os, signal, sys

libc = ctypes.CDLL(None, use_errno=True)
libc.ptrace.argtypes = [ctypes.c_long, ctypes.c_long, ctypes.c_void_p, ctypes.c_void_p]
TRACEME, CONT, SETOPTIONS, O_TRACEEXIT, EVENT_EXIT = 0, 7, 0x4200, 0x40, 6

pid = os.fork()
if pid == 0:
    null = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1):
        os.dup2(null, fd)
    os.close(null)
    libc.ptrace(TRACEME, 0, None, None)
    os.execvp(sys.argv[1], sys.argv[1:])

signal.signal(signal.SIGALRM, lambda *a: os.kill(pid, signal.SIGKILL))
signal.alarm(120)
os.waitpid(pid, 0)  # SIGTRAP nach execve
libc.ptrace(SETOPTIONS, pid, None, O_TRACEEXIT)
libc.ptrace(CONT, pid, None, None)
werte = None
while True:
    _, st = os.waitpid(pid, 0)
    if not os.WIFSTOPPED(st):
        break
    sig = os.WSTOPSIG(st)
    if st >> 16 == EVENT_EXIT:
        with open(f"/proc/{pid}/status") as f:
            v = dict(z.split(":", 1) for z in f)
        werte = (int(v["VmPeak"].split()[0]), int(v["VmHWM"].split()[0]), len(os.listdir(f"/proc/{pid}/fd")))
        sig = 0
    libc.ptrace(CONT, pid, None, 0 if sig in (0, signal.SIGTRAP, signal.SIGSTOP) else sig)
rc = os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st)
if werte is None:
    sys.exit(f"keine Messung (rc={rc})")
print(f"rc={rc} vmpeak={werte[0]} vmhwm={werte[1]} fds={werte[2]}")
