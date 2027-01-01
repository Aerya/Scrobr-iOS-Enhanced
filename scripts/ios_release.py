"""Plan the next tested iOS build and prepare release metadata from the IPA."""
import hashlib
import json
from pathlib import Path
import plistlib
import re
import sys
import zipfile

from altstore_source import make_source


def versions(feed):
    if feed["identifier"] != "net.aerya.scrobr.source":
        raise ValueError("Unexpected source")
    app, = feed["apps"]
    if app["bundleIdentifier"] != "net.aerya.scrobr":
        raise ValueError("Unexpected app")
    return app["versions"]


def next_build(feed, run_number):
    # Reusable workflows inherit their caller's counter, not the iOS counter.
    return max(int(run_number), 1 + max(int(v["buildVersion"]) for v in versions(feed)))


def prepare(ipa, previous, repo, digest):
    if hashlib.sha256(ipa.read_bytes()).hexdigest() != digest:
        raise ValueError("Unexpected IPA digest")
    with zipfile.ZipFile(ipa) as archive:
        app = "Payload/Runner.app/"
        info = plistlib.loads(archive.read(app + "Info.plist"))
        widget = plistlib.loads(archive.read(app + "PlugIns/ScrobrWidget.appex/Info.plist"))
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or not re.fullmatch(r"[1-9][0-9]*", build):
        raise ValueError("Unexpected version")
    if (widget["CFBundleIdentifier"] != "net.aerya.scrobr.CalendarWidget"
            or widget["CFBundleShortVersionString"] != version or widget["CFBundleVersion"] != build):
        raise ValueError("Unexpected widget")
    latest = versions(previous)[0]
    tag = "ios-v" + version
    if version == latest["version"]:
        tag += "-build." + build
    if int(build) < next_build(previous, 1):
        raise ValueError("Build number must increase")
    source = make_source(ipa, repo, tag, previous)
    entry = versions(source)[0]
    if entry["sha256"] != digest:
        raise ValueError("Refusing to publish an older version")
    entry["localizedDescription"] = f"Scrobr iOS {version} (build {build}). Mise à jour du client depuis Scrobr."
    return tag, source


if __name__ == "__main__":
    feed = json.loads(Path(sys.argv[2]).read_text())
    if sys.argv[1] == "build":
        print(next_build(feed, sys.argv[3]))
    elif sys.argv[1] == "prepare":
        tag, source = prepare(Path("dist/Scrobr.ipa"), feed, sys.argv[3], sys.argv[4])
        if len(sys.argv) > 5 and sys.argv[5]:
            versions(source)[0]["localizedDescription"] = sys.argv[5]
        Path("dist/altstore.json").write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n")
        print(tag)
    else:
        raise SystemExit("Expected build or prepare")
