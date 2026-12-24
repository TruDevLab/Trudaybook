"""Проверка окна настроек, поиска и сочетаний в обучении на отдельной демокопии."""

from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tempfile

app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    sys.exit("Проверять можно только отдельную тестовую копию.")
binary = app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(options, keys, *expected):
    with tempfile.TemporaryDirectory(prefix="TrudaybookSettings-") as directory:
        image = Path(directory) / "probe.png"
        run = subprocess.run([binary, "--demo", "--now", "2026-09-23 10:15",
                              "-AppleLanguages", "(ru)", *options, "--key-probe", keys,
                              "--snapshot", image],
                             text=True, capture_output=True, timeout=40, check=True)
        with image.open("rb") as png:
            png.seek(16)  # Ширина и высота в заголовке IHDR.
            size = struct.unpack(">II", png.read(8))
    log = run.stdout + run.stderr
    for marker in ("проба выделения: записано встреч 0, напоминаний 0",
                   "проба выделения: записано заметок 0", *expected):
        if marker not in log:
            sys.exit(f"{' '.join(options)}, {keys} — в журнале ожидалось «{marker}».")
    print(f"{' '.join(options)}, {keys} — проверено", flush=True)
    return size


def settings(*steps):
    # Переходы в одном окне проверяют и повторный поиск после смены вкладки.
    keys = ",".join(f"cmd+f,{query},return" for query, _ in steps)
    return check(("--settings", "general"), keys,
                 *(f"проба настроек: {target}" for _, target in steps))


settings(("погода", "calendars / Погода"),
         ("универсальный доступ", "capture / Текст из других программ"),
         ("шаблон", "notes / Шаблоны заметок"))
initial = settings(("мессенджер", "mail / Вид почты"),
                   ("таймлайн", "calendars / Таймлайн"),
                   ("обучение", "general / Обучение"))
# Прямой вызов вкладки заменяет содержимое как открытого, так и закрытого окна.
reopened = check(("--settings", "general"),
                 "capture-settings,cmd+w,capture-settings,cmd+f,обучение,return",
                 "проба настроек: general / Обучение")
if initial != reopened:
    sys.exit(f"При повторном открытии изменился размер настроек: {initial} → {reopened}.")
check(("--tour", "2"), "cmd+o", "проба обучения: 2 / reminder")
check(("--tour", "9"), "ctrl+shift+n", "проба обучения: 9 / reminder")
check(("--tour", "9"), "ctrl+shift+n,cmd+4", "проба обучения: 9 / note")
