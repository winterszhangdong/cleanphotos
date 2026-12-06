#!/usr/bin/env python3
"""编译 release APK，装到已连接的设备。不打开。

用法（项目根目录）:
    make android-install-release
    make android-install-release ANDROID_SERIAL=<adb 序列号>

只连着一台时直接用它。多台时在终端里选。序列号用 ANDROID_SERIAL 或 SERIAL。
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APK = ROOT / "app" / "build" / "outputs" / "apk" / "release" / "app-release.apk"
# vivo 不写 ro.product.marketname，商品名在 ro.vivo.market.name。
LABEL_PROPS = ("ro.vivo.market.name", "ro.product.marketname", "ro.product.model")


def die(message: str) -> None:
    sys.exit(message)


def parse_adb_devices(text: str) -> list[tuple[str, str]]:
    rows: list[tuple[str, str]] = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("List of devices"):
            continue
        parts = line.split()
        if len(parts) < 2:
            die(f"adb devices 行无法解析: {raw!r}")
        rows.append((parts[0], parts[1]))
    return rows


def parse_choice(answer: str, count: int) -> int | None:
    text = answer.strip()
    if not text.isdigit():
        return None
    number = int(text)
    if number < 1 or number > count:
        return None
    return number - 1


def format_choices(entries: list[tuple[str, str]]) -> str:
    lines = ["接了不止一台设备，选一台："]
    for index, (serial, label) in enumerate(entries, 1):
        shown = serial if label == serial else f"{label}  {serial}"
        lines.append(f"  {index}. {shown}")
    return "\n".join(lines)


def requested_serial(argv: list[str], env: str | None) -> str | None:
    args = argv[1:]
    if len(args) > 1:
        die("只能指定一台")
    if args and args[0].strip():
        return args[0].strip()
    if env and env.strip():
        return env.strip()
    return None


def online_serials(rows: list[tuple[str, str]]) -> list[str]:
    return [serial for serial, state in rows if state == "device"]


def resolve_target(rows: list[tuple[str, str]], chosen: str | None) -> str | None:
    """指定了或只剩一台就返回序列号。多台且没指定时返回 None，由调用方询问。"""
    online = online_serials(rows)
    if chosen:
        if chosen not in online:
            die(f"指定的设备不在线：{chosen}")
        return chosen
    if len(online) == 1:
        return online[0]
    if len(online) > 1:
        return None
    unauthorized = [serial for serial, state in rows if state == "unauthorized"]
    if unauthorized:
        die("设备连上了但 USB 调试没授权")
    offline = [serial for serial, state in rows if state == "offline"]
    if offline:
        die("设备离线：" + " ".join(offline))
    die("没有可装的设备。接上已开 USB 调试的手机，或打开模拟器。")


def label_from_props(serial: str, values: list[str], avd: str) -> str:
    if serial.startswith("emulator-"):
        return avd or serial
    for value in values:
        if value:
            return value
    return serial


def prompt_index(count: int) -> int:
    if not sys.stdin.isatty():
        die("当前不是交互终端。改用 make android-install-release ANDROID_SERIAL=序列号")
    while True:
        try:
            answer = input("编号：")
        except EOFError:
            die("没有选择")
        index = parse_choice(answer, count)
        if index is None:
            print(f"输入 1 到 {count}")
            continue
        return index


def require_adb() -> None:
    if shutil.which("adb") is None:
        die("找不到 adb。把 Android SDK platform-tools 加进 PATH。")


def adb_devices() -> list[tuple[str, str]]:
    proc = subprocess.run(["adb", "devices"], text=True, capture_output=True)
    if proc.returncode != 0:
        die(((proc.stdout or "") + (proc.stderr or "")).strip() or "adb devices 失败")
    return parse_adb_devices(proc.stdout or "")


def prop_value(serial: str, prop: str) -> str:
    proc = subprocess.run(
        ["adb", "-s", serial, "shell", "getprop", prop],
        text=True,
        capture_output=True,
    )
    return (proc.stdout or "").strip().strip("\r")


def avd_name(serial: str) -> str:
    proc = subprocess.run(
        ["adb", "-s", serial, "emu", "avd", "name"],
        text=True,
        capture_output=True,
    )
    for raw in (proc.stdout or "").splitlines():
        name = raw.strip().strip("\r")
        if name and name != "OK":
            return name
    return ""


def device_label(serial: str) -> str:
    if serial.startswith("emulator-"):
        return label_from_props(serial, [], avd_name(serial))
    values = [prop_value(serial, prop) for prop in LABEL_PROPS]
    return label_from_props(serial, values, "")


def choose_serial(rows: list[tuple[str, str]], chosen: str | None) -> tuple[str, str]:
    serial = resolve_target(rows, chosen)
    if serial is None:
        serials = online_serials(rows)
        entries = [(item, device_label(item)) for item in serials]
        print(format_choices(entries), flush=True)
        serial = serials[prompt_index(len(serials))]
        label = entries[serials.index(serial)][1]
        return serial, label
    return serial, device_label(serial)


def install(serial: str) -> None:
    # 不用 ./gradlew installRelease：Gradle daemon 沿用启动时的环境，
    # 这次传入的 ANDROID_SERIAL 到不了 adb，多台设备时会装错或直接失败。
    built = subprocess.run(["./gradlew", "assembleRelease"], cwd=ROOT)
    if built.returncode != 0:
        sys.exit(built.returncode)
    if not APK.is_file():
        die(f"找不到 {APK}")
    # -d：本机 versionCode 可能低于这台设备上已经装过的发版包。
    installed = subprocess.run(["adb", "-s", serial, "install", "-r", "-d", str(APK)])
    if installed.returncode != 0:
        sys.exit(installed.returncode)


def main() -> None:
    require_adb()
    chosen = requested_serial(sys.argv, os.environ.get("ANDROID_SERIAL") or os.environ.get("SERIAL"))
    serial, label = choose_serial(adb_devices(), chosen)
    print(f"装到 {label}（{serial}）")
    install(serial)


if __name__ == "__main__":
    main()
