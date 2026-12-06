#!/usr/bin/env python3
"""Run xcodes on a private terminal and route Apple prompts to macOS dialogs."""

import errno
import os
import pty
import re
import select
import signal
import subprocess
import sys
import termios

ANSI = re.compile(rb"\x1b\[[0-?]*[ -/]*[@-~]")
PROMPTS = (
    (re.compile(rb"^Apple ID:\s*$", re.I), "Enter your Apple Account email address.", False),
    (re.compile(rb"^Apple ID Password(?: \([^\r\n]*\))?:\s*$", re.I), "Enter your Apple Account password.", True),
    (re.compile(rb"^Enter the \d+[- ]digit code[^\r\n]*:\s*$", re.I),
     "Enter the verification code from your trusted device, or enter sms to request a text message.", True),
    (re.compile(rb"^Select a trusted phone number to receive a code via SMS:\s*$", re.I),
     "Enter the number next to your trusted phone in the installer log.", False),
)

DIALOG = '''
on run argv
    activate
    set question to item 1 of argv
    if item 2 of argv is "hidden" then
        set reply to display dialog question default answer "" with hidden answer ¬
            with title "Apple Developer Downloads" buttons {"Cancel", "Continue"} ¬
            default button "Continue" cancel button "Cancel"
    else
        set reply to display dialog question default answer "" ¬
            with title "Apple Developer Downloads" buttons {"Cancel", "Continue"} ¬
            default button "Continue" cancel button "Cancel"
    end if
    return text returned of reply
end run
'''


def ask(question, hidden):
    reply = subprocess.run(
        ["/usr/bin/osascript", "-e", DIALOG, question, "hidden" if hidden else "plain"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=False,
    )
    if reply.returncode != 0:
        return None
    answer = reply.stdout.removesuffix(b"\n")
    if not answer or any(character < 32 or character == 127 for character in answer):
        return None
    return answer


def main(command):
    pid, fd = pty.fork()
    if pid == 0:
        settings = termios.tcgetattr(0)
        settings[3] &= ~(termios.ECHO | termios.ECHONL)
        termios.tcsetattr(0, termios.TCSANOW, settings)
        os.execv(command[0], command)

    pending = b""
    submitted = set()
    last_progress = None
    result = None
    try:
        while True:
            if not select.select([fd], [], [], 120)[0]:
                print("[xcode-download] Apple sent no response for two minutes. Retry Install / Resume.", flush=True)
                result = 75
                break
            try:
                data = os.read(fd, 8192)
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                break
            if not data:
                break
            pending += data
            lines = pending.split(b"\n")
            pending = lines.pop()
            for raw in lines:
                line = ANSI.sub(b"", raw).strip(b"\r")
                for answer in submitted:
                    line = line.replace(answer, b"[redacted]") if line == answer else line
                if not line:
                    continue
                if b"Downloading Xcode" in line and b"%" in line:
                    if line == last_progress:
                        continue
                    last_progress = line
                print(line.decode("utf-8", "replace"), flush=True)
            prompt = ANSI.sub(b"", pending).strip(b"\r")
            for pattern, question, hidden in PROMPTS:
                if not pattern.fullmatch(prompt):
                    continue
                print("[xcode-download] authenticating with Apple in a macOS dialog.", flush=True)
                answer = ask(question, hidden)
                if answer is None:
                    print("[xcode-download] Apple sign-in cancelled.", flush=True)
                    result = 130
                    break
                submitted.add(answer)
                pending = b""
                os.write(fd, answer + b"\n")
                break
            if result is not None:
                break
    except KeyboardInterrupt:
        result = 130
    finally:
        if result is not None:
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        os.close(fd)
        _, child = os.waitpid(pid, 0)
    if result is not None:
        return result
    if pending:
        print(ANSI.sub(b"", pending).decode("utf-8", "replace").strip(), flush=True)
    return os.waitstatus_to_exitcode(child)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
