"""Build and test the Vaultwarden Connect IQ app."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
TARGET = "fr170"


def sdk_path():
    configured = os.environ.get("CONNECTIQ_SDK")
    if configured:
        return Path(configured).expanduser().resolve()
    config = Path(os.environ.get("APPDATA", "/nonexistent")) / "Garmin/ConnectIQ/current-sdk.cfg"
    if config.is_file():
        return Path(config.read_text(encoding="utf-8-sig").strip()).resolve()
    raise SystemExit("Install Garmin Connect IQ SDK and the fr170 profile.")


def java_tool(sdk, name, *args, timeout=None, capture=False):
    command = ["java", "-cp", str(sdk / "bin/monkeybrains.jar"),
               "com.garmin.monkeybrains." + name, *map(str, args)]
    if capture:
        return subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=timeout)
    return subprocess.run(command, cwd=ROOT, check=True, timeout=timeout)


def compile_app(sdk, key, action):
    build = ROOT / "build"; build.mkdir(exist_ok=True)
    app = build / ("Vaultwarden-tests.prg" if action == "test" else
                    "Vaultwarden-preview.iq" if action == "package" else "Vaultwarden.prg")
    jungle = ROOT / "tests.jungle" if action == "test" else ROOT / "monkey.jungle"
    flags = ["-d", TARGET]
    if action == "package": flags = ["-e", "-r"]
    elif action == "sideload": flags.append("-r")
    elif action == "test": flags.append("-t")
    java_tool(sdk, "Monkeybrains", "-f", jungle, "-y", key, "-o", app, "-w", "-l", "0", *flags)
    settings = build / "Vaultwarden-settings.json"
    if settings.is_file() and action in ("sideload", "package"):
        helper = ROOT / "scripts" / "sideload-settings"
        helper.mkdir(parents=True, exist_ok=True)
        shutil.copy2(settings, helper / settings.name)
        print(f"{(helper / settings.name).relative_to(ROOT)}")
    print(f"{app.relative_to(ROOT)} ({app.stat().st_size:,} bytes)")
    return app


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("doctor", "build", "sideload", "package", "test", "simulator"))
    parser.add_argument("--key")
    args = parser.parse_args()
    sdk = sdk_path()
    if not (sdk / "bin/monkeybrains.jar").is_file() or not shutil.which("java"):
        raise SystemExit("SDK compiler jar and Java runtime are required.")
    if args.action == "doctor":
        print(sdk); java_tool(sdk, "Monkeybrains", "-v"); return
    if args.action == "simulator":
        launcher = sdk / "bin" / ("simulator.exe" if os.name == "nt" else "connectiq")
        subprocess.Popen([str(launcher)], cwd=launcher.parent); return
    key = Path(args.key).expanduser().resolve() if args.key else ROOT / ".local/developer-key.der"
    if not key.is_file(): raise SystemExit("Set --key or create .local/developer-key.der.")
    app = compile_app(sdk, key, args.action)

if __name__ == "__main__":
    main()
