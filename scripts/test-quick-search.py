"""Проверка ⌘O через системное меню и настоящие окна отдельной демокопии."""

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


def check(name, keys, *expected, options=(), events=0, reminders=0):
    with tempfile.TemporaryDirectory(prefix="TrudaybookQuick-") as directory:
        run = subprocess.run([binary, "--demo", "--now", "2026-09-23 10:15",
                              "-AppleLanguages", "(ru)", *options, "--key-probe", "cmd+o," + keys,
                              "--snapshot", Path(directory) / "probe.png"],
                             text=True, capture_output=True, timeout=40, check=True)
    counts = f"проба выделения: записано встреч {events}, напоминаний {reminders}"
    for line in ("повторов нет", "окно «Найти или создать…»", *expected, counts):
        if line not in run.stdout + run.stderr:
            sys.exit(f"{name} — в проверочной копии нет ожидаемой строки «{line}».")
    print(f"{name} — проверено", flush=True)


# При клавиатурной навигации пробел в запросе не должен нажать кнопку закрытия.
check("Фокус при открытии поиска", "План на завтра,wait",
      "«План на завтра» — окно «Найти или создать…»", f"текст {len('План на завтра')},",
      options=("-AppleKeyboardUIMode", "2"))
check("Напоминание и его повторный поиск",
      "Купить хлеб завтра,return,return,wait,cmd+o,Купить хлеб завтра,return,wait",
      "раздел: calendar", "выбрано reminder «Купить хлеб»", reminders=1)
check("Переход по дате и стрелкам", "завтра,down,down,return,wait",
      "раздел: calendar", "выбрано event", options=("--section", "notes"))
check("Встреча с интервалом", "Смета завтра с 14:30 до 15:15,cmd+2,return,wait",
      "окно «Быстрое создание»", events=1)
check("Выбор спорного срока", "Продлить пропуск завтра или в пятницу,cmd+1,return,wait",
      "«return» — окно «Быстрое создание»")
check("Письмо из другого раздела", "отчёт,return,wait", "окно «Отчёт по продажам за неделю»",
      options=("--section", "calendar", "--two-boxes"))
check("Письмо по фразе", "отчёт,cmd+3,return,wait", "окно «Быстрое создание»", "окно «отчёт»")
check("Создание и поиск заметки", "Хлеб с кориандром,cmd+4,wait,cmd+o,кориандром,return,wait",
      "раздел: notes", "«return» — окно «Trudaybook»", "VisualNoteWebView")
check("Сохранность ответа", "завтра,return,esc,wait",
      "«return» — окно «Найти или создать…»", "«esc» — окно «Trudaybook»", "ответ открыт",
      options=("--section", "mail", "--select", "mail", "--reply"))
