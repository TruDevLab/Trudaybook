"""Проверка черновиков на вымышленных письмах в отдельной демоверсии."""
import argparse
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("--backend", choices=("builtin", "ollama"), default="builtin")
parser.add_argument("--model", help="Имя модели Ollama или название встроенной модели в журнале")
parser.add_argument("--builtin-id", help="SHA-256 установленного GGUF в кэше демоверсии")
parser.add_argument("--output", type=Path, help="Оставить снимки для оценки замечаний")
args = parser.parse_args()
if args.builtin_id and args.backend != "builtin":
    parser.error("Укажите --backend builtin для проверки файла GGUF.")
choice = ["-aiBuiltinModel", args.builtin_id] if args.builtin_id else []
engine_name = args.model or ("Qwen3.5 4B" if args.backend == "builtin" else "qwen3:4b-instruct")
if "cloud" in re.split(r"[:/_.-]", engine_name.lower()):
    parser.error("Нужна локальная модель Ollama.")
info = plistlib.loads((args.app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    parser.error("Нужна отдельная демоверсия.")
binary = args.app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(directory, name, *options, sample=None, issues=0, answered=0, partial=0, missed=0, ungraded=0,
          meaning=None):
    image = directory / (name + ".png")
    sample = sample or name
    enabled = sample not in {"offline", "status-offline", "apply"}
    process = subprocess.run(
        [binary, "--demo", "--now", "2026-09-23 10:15", "--size", "1450x1000",
         "-AppleLanguages", "(ru)", "-aiBackend", args.backend, *choice, "-aiModel", engine_name, "-aiChatModel", engine_name,
         "-aiEnabled", "YES" if enabled else "NO", "-aiAutoLabel", "NO",
         *options, "--check-mail", sample, "--snapshot", image],
        capture_output=True, text=True, timeout=330, check=True)
    log = process.stdout + process.stderr
    expected = (f"проба проверки письма: замечаний {issues}, отвечено {answered}, частично {partial}, "
                f"пропущено {missed}, без оценки {ungraded}, текст сохранён true")
    # Без прямых вопросов модель всё равно проверяет смысл. Предупреждение
    # о новом обещании и правка пунктуации доступны и при выключенном ИИ.
    called = f"— {engine_name}\n" in log
    meaning_ok = meaning is None or any("проба смысла письма:" in line and meaning in line
                                        for line in log.splitlines())
    undo_ok = sample != "apply" or "проба правки письма: отмена true, повтор true" in log
    if not image.is_file() or expected not in log or not meaning_ok or not undo_ok or called != enabled:
        print(f"{name} — проверьте замечания, смысл, сохранность текста и вызов модели", flush=True)
        for line in log.splitlines():
            if "проба проверки письма:" in line or "проба смысла письма:" in line or "проба правки письма:" in line:
                print(line, flush=True)
        return False
    print(f"{name} — проверено", flush=True)
    return True


with tempfile.TemporaryDirectory(prefix="TrudaybookReview-") as tmp:
    directory = args.output or Path(tmp)
    directory.mkdir(exist_ok=True, parents=True)
    reply = ["--section", "home", "--select", "mail", "--reply"]
    chat = ["--section", "mail", "-mailMessenger", "YES", "--search", "Прототип", "--select", "mail"]
    results = [
        check(directory, "incomplete", *reply, "--signature", "В 15:00 мне удобно.", issues=1, answered=2, missed=1),
        check(directory, "ready", *reply, answered=3),
        check(directory, "compound", *reply, answered=1, missed=1),
        check(directory, "partial", *reply, partial=1),
        check(directory, "offline", *reply, issues=1, ungraded=3),
        check(directory, "status", *reply, meaning="срок true, правка true, по теме true"),
        check(directory, "apply", *reply, "--signature", "С уважением, Мария", meaning="срок true, правка true"),
        check(directory, "status-safe", *reply, meaning="срок false, правка false, по теме true"),
        check(directory, "status-offline", *reply,
              meaning="срок true, правка true, по теме false, другая тема false"),
        check(directory, "unrelated", *reply, meaning="другая тема true"),
        check(directory, "long", *reply, answered=1),
        check(directory, "new", "--section", "home", "--new", "mail", issues=3),
        check(directory, "attached", "--section", "home", "--new", "mail", "--attach", sample="new", issues=2),
        check(directory, "clarity", "--section", "home", "--new", "mail", issues=3),
        check(directory, "chat", *chat),
        check(directory, "chat-reply", *chat, sample="incomplete", issues=1, answered=2, missed=1),
    ]
    if not all(results):
        raise SystemExit(1)
