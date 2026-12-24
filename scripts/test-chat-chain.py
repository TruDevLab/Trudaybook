"""Ответ на реплику и архив цепочки на отдельной демопочте."""
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    sys.exit("Проверять можно только отдельную тестовую копию.")
binary = app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(person, steps, expected, *args):
    with tempfile.TemporaryDirectory(prefix="TrudaybookChat-") as directory:
        image = Path(directory) / "probe.png"
        process = subprocess.run(
            [binary, "--demo", "--now", "2026-09-23 10:15", "-AppleLanguages", "(ru)",
             "--section", "mail", "-mailMessenger", "YES", "-groupMailByPerson", "YES" if person else "NO",
             "--search", "Прототип", "--select", "mail", *args, "--key-probe", steps, "--snapshot", image],
            capture_output=True, text=True, timeout=45, check=True)
        if not image.is_file():
            sys.exit("Нет снимка для проверки")
    states = [line.split("проба чата: ")[1] for line in (process.stdout + process.stderr).splitlines()
              if "проба чата: " in line]
    if len(states) != len(expected) or not all(a in b for a, b in zip(expected, states)):
        sys.exit(f"{steps}\nОжидалось {expected}, в журнале {states}")
    print(f"{steps} — проверено", flush=True)


# Проверяем, что при переключении реплик черновик не уходит другому получателю.
check(True, "chat-chain,wait,chat-first,Да,chat-check,chat-last,chat-check,chat-first,chat-check",
      ["писем 3, ответ 0, связь true, символов 2", "ответ 2, связь true, символов 6",
       "ответ 0, связь true, символов 2"], "--message", "Второй")
check(True, "chat-chain,wait,chat-archive,wait,chat-check,esc,wait,chat-back",
      ["к переносу 2, ожидают 0, архив 0"])
check(False, "cmd+e,wait,chat-check,chat-confirm,chat-check,chat-undo,chat-check",
      ["к переносу 3, ожидают 0, архив 0", "ожидают 3, архив 3", "ожидают 0, архив 0"])
check(False, "cmd+e,wait,chat-check,chat-confirm-undo,chat-check",
      ["к переносу 3, ожидают 0, архив 0", "к переносу 0, ожидают 0, архив 0"])
check(False, "chat-swipe,wait,chat-check,chat-confirm,chat-flush,wait,chat-check",
      ["к переносу 3, ожидают 0, архив 0", "ожидают 0, архив 3"], "--two-boxes")
