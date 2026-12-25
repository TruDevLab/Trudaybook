"""Проверка сохранённого Markdown после ввода в обоих редакторах демоверсии."""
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


def check(steps, expected):
    root = Path(tempfile.gettempdir())
    before = set(root.glob("TrudaybookNotes-*"))
    with tempfile.TemporaryDirectory(prefix="TrudaybookList-") as directory:
        image = Path(directory) / "probe.png"
        subprocess.run(
            [binary, "--demo", "--now", "2026-09-23 10:15", "-AppleLanguages", "(ru)",
             "--section", "notes", "--notes-preview", "new", "--key-probe", steps,
             "--snapshot", image],
            capture_output=True, text=True, timeout=45, check=True)
        if not image.is_file():
            sys.exit("Нет снимка для проверки")
        created = set(root.glob("TrudaybookNotes-*")) - before
        notes = (path for folder in created if not folder.is_symlink()
                 for path in folder.glob("Notes/*/*.md") if not path.is_symlink())
        if not any(path.read_text().strip() == expected for path in notes):
            sys.exit(f"Проверка не прошла — {steps}")
        print(f"Проверено — {steps}", flush=True)


check("План,return,-,space,Один,return,Два,return,return,Конец",
      "# План\n\n- Один\n- Два\n\nКонец")
check("- Первый,return,tab,Второй,return,Третий,return,return,Итог",
      "- Первый\n    - Второй\n    - Третий\n- Итог")
check("Дела,return,- [x] Готово,return,Сделать,return,return,Конец",
      "# Дела\n\n- [x] Готово\n- [ ] Сделать\n\nКонец")
# После паузы новая заметка уже переименована по заголовку.
check("Задачи,return,- Один,return,Два,wait,wait,note-test-reopen,wait,cmd+down,return,Три",
      "# Задачи\n\n- Один\n- Два\n- Три")
check("note-test-source,wait,- Первый,return,Второй,return,return,8. Ещё,return,Девять",
      "- Первый\n- Второй\n8. Ещё\n9. Девять")
