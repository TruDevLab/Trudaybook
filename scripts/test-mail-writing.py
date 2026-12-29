"""Команды редакторов на вымышленных письмах с уже установленной местной моделью."""
from pathlib import Path
import argparse
import plistlib
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("--backend", choices=("builtin", "ollama"), default="builtin")
parser.add_argument("--model", help="Имя модели Ollama или название встроенной модели в журнале")
parser.add_argument("--builtin-id", help="SHA-256 установленного GGUF в кэше демоверсии")
parser.add_argument("--output", type=Path, help="Оставить снимки для оценки текста")
args = parser.parse_args()
if args.builtin_id and args.backend != "builtin":
    parser.error("Укажите --backend builtin для проверки файла GGUF.")
choice = ["-aiBuiltinModel", args.builtin_id] if args.builtin_id else []
engine_name = args.model or ("Qwen3.5 4B" if args.backend == "builtin" else "qwen3:4b-instruct")
info = plistlib.loads((args.app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    parser.error("Нужна отдельная демоверсия.")
binary = args.app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(directory, name, *options):
    image = directory / (name + ".png")
    process = subprocess.run(
        [binary, "--demo", "--now", "2026-09-23 10:15", "--size", "1450x1000",
         "-AppleLanguages", "(ru)", "-aiBackend", args.backend, *choice, "-aiModel", engine_name, "-aiChatModel", engine_name,
         *options, "--snapshot", image],
        capture_output=True, text=True, timeout=330, check=True)
    log = process.stdout + process.stderr
    expected = ("проба темы письма: тема заполнена true, текст сохранён true" if name == "subject"
                else "проба правки письма: отмена true, повтор true")
    if not image.is_file() or expected not in log or f"— {engine_name}\n" not in log:
        print(f"{name} — проверьте доступность модели и результат в редакторе", flush=True)
        return False
    print(f"{name} — проверено", flush=True)
    return True


with tempfile.TemporaryDirectory(prefix="TrudaybookWriting-") as tmp:
    directory = args.output or Path(tmp)
    directory.mkdir(exist_ok=True, parents=True)
    compose = ["--section", "home", "--new", "mail", "--signature", "С уважением, Алексей"]
    chat = ["--section", "mail", "-mailMessenger", "YES", "--search", "Прототип", "--select", "mail"]
    results = [check(directory, action, *compose, "--rewrite", action)
               for action in ("compose", "fix", "improve", "structure", "shorter", "formal", "friendly")]
    results.append(check(directory, "subject", "--section", "home", "--new", "mail", "--suggest-subject"))
    results.append(check(directory, "template", "--section", "home", "--select", "mail", "--reply", "--template"))
    results.append(check(directory, "chat-rewrite", *chat, "--rewrite", "shorter"))
    results.append(check(directory, "chat-template", *chat, "--template"))
    if not all(results):
        raise SystemExit(1)
