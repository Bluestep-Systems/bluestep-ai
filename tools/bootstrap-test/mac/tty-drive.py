#!/usr/bin/python3
"""Runs a command in a terminal of its own and answers its questions, for bootstrap-test.sh.

  tty-drive.py 'text to wait for=>keys to send' ... -- command [args]

Keys are sent plus Enter; a trailing \\c sends them without Enter, and \\e is the Esc key. Prints
everything the terminal showed and returns the command's exit code (99 when it ran out of time).
"""
import os
import pty
import select
import sys
import time

cut = sys.argv.index('--')
steps = [a.split('=>', 1) for a in sys.argv[1:cut]]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[cut + 1], sys.argv[cut + 1:])
seen, start, end = b'', 0, time.time() + 90
while time.time() < end:
    if select.select([fd], [], [], 0.2)[0]:
        try:
            data = os.read(fd, 65536)
        except OSError:
            break
        if not data:
            break
        seen += data
    if steps:
        at = seen.find(steps[0][0].encode(), start)
        if at >= 0:
            start = at + len(steps[0][0])
            keys = steps.pop(0)[1].replace('\\e', '\x1b')
            time.sleep(0.4)  # let the program start reading
            os.write(fd, (keys[:-2] if keys.endswith('\\c') else keys + '\r').encode())
else:
    os.kill(pid, 9)
    sys.stdout.write(seen.decode(errors='replace') + '\nTTY-DRIVE: out of time\n')
    sys.exit(99)
status = os.waitpid(pid, 0)[1]
sys.stdout.write(seen.decode(errors='replace').replace('\r\n', '\n'))
if steps:
    sys.stdout.write('\nTTY-DRIVE: never asked: %s\n' % steps[0][0])
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 98)
