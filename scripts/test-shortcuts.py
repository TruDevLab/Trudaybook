"""Проверка сочетаний через меню и фокус отдельных окон демоверсии."""

from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    sys.exit("Проверять можно только отдельную тестовую копию.")
binary = app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(name, steps, expected, *args, note=None, events=(), retry=True):
    root = Path(tempfile.gettempdir())
    before = set(root.glob("TrudaybookNotes-*")) if note else set()
    with tempfile.TemporaryDirectory(prefix="TrudaybookKeys-") as directory:
        image = Path(directory) / "probe.png"
        process = subprocess.run(
            [binary, "--demo", "--now", "2026-09-23 10:15", "-AppleLanguages", "(ru)",
             "-mailMessenger", "NO", "-mailReadMode", "manual", *args,
             "--key-probe", steps, "--snapshot", image],
            capture_output=True, text=True, timeout=45, check=True)
        log = process.stdout + process.stderr
        # macOS иногда не отдаёт фокус сразу после выхода предыдущей копии.
        # Если клавишам вообще некуда было идти, повторяем один раз.
        if retry and "— окно «—», фокус —" in log and "— окно «Trudaybook»" not in log:
            return check(name, steps, expected, *args, note=note, events=events, retry=False)
        if not image.is_file() or "повторов нет" not in log:
            sys.exit(f"{name} — нет снимка или обнаружены повторы сочетаний.")
        states = re.findall(r"проба сочетаний: (.+)", log)
        if len(states) != len(expected) or not all(a in b for a, b in zip(expected, states)):
            sys.exit(f"{name} — ожидалось {expected}, в журнале {states}")
        for event in events:
            if event not in log:
                sys.exit(f"{name} — не найден переход «{event}».")
        if note is not None:
            created = set(root.glob("TrudaybookNotes-*")) - before
            notes = (path for folder in created if not folder.is_symlink()
                     for path in folder.glob("Notes/**/*.md") if not path.is_symlink())
            if not any(path.read_text().strip() == note for path in notes):
                sys.exit(f"{name} — не совпадает сохранённая разметка.")
    print(f"{name} — проверено", flush=True)
    return states


check("Обзор месяца, года, недели и дня",
      "cmd+],shortcut-check,cmd+[,cmd+opt+4,cmd+],shortcut-check,cmd+t,cmd+opt+2,cmd+[,shortcut-check,"
      "cmd+opt+1,cmd+],shortcut-check,cmd+opt+3,cmd+t,shortcut-check",
      ["вид month, сдвиг 30,", "вид year, сдвиг 365,", "вид week, сдвиг -7,",
       "вид day, сдвиг -6,", "вид month, сдвиг 0,"], "--calendar", "month")
check("Независимый календарь дня",
      "cmd+opt+l,cmd+],shortcut-check,cmd+t,shortcut-check,esc,shortcut-check",
      ["сдвиг 0, панель true 1", "сдвиг 0, панель true 0", "панель false 0"], "--section", "mail")
states = check("Прочитанность двух писем и защита скрытого выделения",
               "cmd+shift+u,shortcut-check,cmd+shift+u,shortcut-check,cmd+opt+l,cmd+shift+u,cmd+e,shortcut-check",
               ["/2,", "/2,", "панель true"], "--section", "mail", "--multi", "2", "--size", "900x740")
read = [state.split("читано ")[1].split(",")[0] for state in states]
if set(read[:2]) != {"0/2", "2/2"} or read[2] != read[1]:
    sys.exit(f"Проблема с состоянием выделения {read}")
check("Поиск по тексту и по списку заметок",
      "cmd+f,текст,cmd+g,shortcut-check,esc,cmd+opt+f,План,shortcut-check",
      ["запрос 0, поиск true", "запрос 4, поиск false"], "--section", "notes", "--notes-preview", "folder")
check("Новая заметка и маркированный список",
      "cmd+shift+j,wait,План,return,cmd+shift+*,Раз,return,Два,shortcut-check",
      ["заметки free"], "--section", "mail", note="# План\n\n- Раз\n- Два")
check("Markdown и русская раскладка",
      "note-test-source,wait,cmd+и,План,cmd+right,return,cmd+shift+7,Раз,return,Два,shortcut-check",
      ["заметки free"], "--section", "notes", "--notes-preview", "new", "--size", "1200x900",
      note="**План**\n1. Раз\n2. Два")
check("Оформление активного ответа и защита от архивации при вводе",
      "Привет,cmd+a,cmd+и,cmd+ш,cmd+г,cmd+e,shortcut-check,cmd+b,cmd+i,cmd+u,shortcut-check",
      ["формат 111", "формат 000"], "--section", "mail", "--select", "mail", "--reply")
check("Справка и возврат из палитры с русской раскладкой",
      "cmd+/,список,return,tab,shift+tab,shortcut-check,cmd+w,cmd+o,tab,shift+tab,cmd+щ,shortcut-check",
      ["справка true", "справка false"], "--section", "mail",
      events=("«return» — окно «Сочетания клавиш»", "«tab» — окно «Сочетания клавиш»",
              "«shift+tab» — окно «Найти или создать…»", "«cmd+щ» — окно «Trudaybook»"))
