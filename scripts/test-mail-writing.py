"""Команды редакторов на вымышленных письмах с уже установленной местной моделью."""
from pathlib import Path
import argparse
import plistlib
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("--model", default="qwen3:8b")
parser.add_argument("--output", type=Path, help="Оставить снимки для оценки текста")
args = parser.parse_args()
info = plistlib.loads((args.app / "Contents" / "Info.plist").read_bytes())
if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
    parser.error("Нужна отдельная демоверсия.")
binary = args.app / "Contents" / "MacOS" / info["CFBundleExecutable"]


def check(directory, name, *options):
    image = directory / (name + ".png")
    process = subprocess.run(
        [binary, "--demo", "--now", "2026-09-23 10:15", "--size", "1450x1000",
         "-AppleLanguages", "(ru)", "-aiModel", args.model, "-aiChatModel", args.model,
         *options, "--snapshot", image],
        capture_output=True, text=True, timeout=330, check=True)
    log = process.stdout + process.stderr
    expected = ("проба темы письма: тема заполнена true, текст сохранён true" if name == "subject"
                else "проба правки письма: отмена true, повтор true")
    if not image.is_file() or expected not in log or f"— {args.model}\n" not in log:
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
