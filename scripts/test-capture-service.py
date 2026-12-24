"""Проверка службы macOS при холодном запуске без доступа к обычному профилю."""

from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time

snapshot, identity, lsregister = sys.argv[1:]
bundle_id = "com.trudaybook.Trudaybook.demo.service"
port = "TrudaybookServiceDemo"
name = "TrudaybookServiceDemoCapture"
with tempfile.TemporaryDirectory(prefix="TrudaybookService-", dir=Path(snapshot).parent) as tmp:
    directory = Path(tmp)
    app = directory / (port + ".app")
    shutil.copytree(snapshot, app, symlinks=True)
    plist = app / "Contents" / "Info.plist"
    info = plistlib.loads(plist.read_bytes())
    if info["CFBundleIdentifier"] != "com.trudaybook.Trudaybook.demo":
        sys.exit("Проверять можно только отдельную тестовую копию.")
    binary = app / "Contents" / "MacOS" / info["CFBundleExecutable"]
    code = binary.read_bytes()
    if bundle_id.encode() not in code:
        sys.exit("В этой сборке нет принудительного тестового режима для службы.")
    if b"service-result.txt" not in code:
        sys.exit("Проверке холодного запуска нужна отладочная копия. Выполните make test-capture-service.")
    service, = plistlib.loads(Path("Resources/Info.plist").read_bytes())["NSServices"]
    service.update(NSPortName=port, NSMenuItem={"default": name})
    info.update(CFBundleName=port, CFBundleDisplayName=port, CFBundleIdentifier=bundle_id, NSServices=[service])
    plist.write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", identity, "--timestamp=none",
                    "--entitlements", "Resources/Trudaybook.entitlements", app], check=True)

    # Вызов от другого процесса, через системный диспетчер и отдельный
    # буфер. Не регистрируем службу настоящего приложения и не читаем .general.
    client = directory / "client.swift"
    client.write_text('''
import AppKit
let app = NSApplication.shared
let board = NSPasteboard.withUniqueName()
board.setString("Обсудить смету завтра с 14:30 до 15:15", forType: .string)
let ok = NSPerformService(CommandLine.arguments[1], board)
// Без NSReturnTypes клиент получает управление сразу. Буфер запроса
// должен дожить до запуска службы в другом процессе.
RunLoop.current.run(until: Date().addingTimeInterval(6))
board.releaseGlobally()
exit(ok ? 0 : 1)
''')
    executable = directory / "client"
    subprocess.run(["swiftc", client, "-o", executable], check=True)
    result = directory / "service-result.txt"
    try:
        subprocess.run([lsregister, "-f", app], check=True)
        subprocess.run(["/System/Library/CoreServices/pbs", "-update"], check=True)
        time.sleep(2)
        invoked = subprocess.run([executable, name], timeout=20)
        for _ in range(60):
            if result.exists():
                break
            time.sleep(0.2)
        if not result.exists():
            sys.exit("Служба не запустилась или проверочная копия не ответила.")
        outcome = result.read_text()
        if invoked.returncode != 0 or outcome != "ok":
            sys.exit(f"Служба вернула {invoked.returncode}, проверка окна — {outcome}")
        print("Служба передала текст при запуске. Панель видна, главное окно скрыто.")
    finally:
        subprocess.run([lsregister, "-u", app])
