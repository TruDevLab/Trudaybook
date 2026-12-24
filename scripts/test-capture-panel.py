"""Проверка панели, сочетаний и количества записей в отдельной демокопии."""

from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    sys.exit("Проверять можно только отдельную тестовую копию.")
demo = app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(keys, sample=None, *, events=0, reminders=0, notes=0, expect=()):
    args = ["--capture-sample", sample] if sample else []
    with tempfile.TemporaryDirectory(prefix="TrudaybookCapture-") as directory:
        run = subprocess.run([demo, "--demo", "--now", "2026-09-23 10:15",
                              "-AppleLanguages", "(ru)", *args, "--key-probe", keys,
                              "--snapshot", Path(directory) / "demo.png"],
                             text=True, capture_output=True, timeout=40, check=True)
    label = sample or "настройки"
    for marker in ("повторов нет", *expect,
                   f"проба выделения: записано встреч {events}, напоминаний {reminders}",
                   f"проба выделения: записано заметок {notes}"):
        if marker not in run.stdout + run.stderr:
            sys.exit(f"Проверка {label}, {keys} не прошла. Ожидалось — {marker}.")
    print(f"{label}, {keys} — встреч {events}, напоминаний {reminders}, заметок {notes}", flush=True)


check("return,return", "interval", events=1)
check("return,return", "reminder", reminders=1)
check("return", "ambiguous")
check("esc", "interval")
check("return,return", "note", notes=1, expect=("VisualNoteWebView",))
check("capture-settings,capture-example,ctrl+shift+n,cmd+4,return,wait",
      notes=1, expect=("«ctrl+shift+n» — окно «Создать из выделения…»", "VisualNoteWebView"))
check("capture-settings,capture-record,opt+space,capture-example,opt+space,return",
      reminders=1, expect=("«opt+space» — окно «Создать из выделения…»",))
check("capture-settings,capture-record,cmd+shift+n,esc,capture-example,ctrl+shift+n,cmd+4,esc",
      expect=("«cmd+shift+n» — окно «Настройки»", "«ctrl+shift+n» — окно «Создать из выделения…»"))
