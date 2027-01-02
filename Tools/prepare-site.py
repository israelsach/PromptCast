"""Stage the static install page. No credentials or publishing operations."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
from tempfile import TemporaryDirectory
from urllib.request import urlopen

root = Path(__file__).resolve().parent.parent
docs = root / "Docs"
parser = argparse.ArgumentParser(description=__doc__)
mode = parser.add_mutually_exclusive_group(required=True)
mode.add_argument("--preview", type=Path, metavar="RELEASE_DIR", help="Bundle local downloads for offline use.")
mode.add_argument("--pages", action="store_true", help="Validate the public GitHub release before staging.")
args = parser.parse_args()

info = plistlib.loads((root / "Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
build = int(info["CFBundleVersion"])
tag = f"v{version}-build-{build}"
stem = f"PromptCast-build-{build}"
base = f"https://github.com/israelsach/PromptCast/releases/download/{tag}/"
dest = root / ".build" / ("pages" if args.pages else "preview")
if dest.exists() or dest.is_symlink():
    parser.error(f"Move the existing {dest} aside first.")
pins = json.loads((docs / "release.js").read_text().split("=", 1)[1].strip().rstrip(";"))
if pins["version"] != version or pins["build"] != build:
    parser.error("Release pins and Info.plist disagree.")
dest.parent.mkdir(exist_ok=True)
with TemporaryDirectory(dir=dest.parent) as directory:
    stage = Path(directory) / "site"
    downloads = stage / "Downloads"
    downloads.mkdir(parents=True)
    for name in (stem + ".zip", stem + ".dmg", "SHA256SUMS.txt"):
        target = downloads / name
        if args.preview:
            shutil.copyfile(args.preview / name, target)
        else:
            with urlopen(base + name, timeout=30) as response, target.open("wb") as out:
                if not response.geturl().startswith("https://"):
                    parser.error("Release download must use HTTPS.")
                shutil.copyfileobj(response, out)
    checksums = (downloads / "SHA256SUMS.txt").read_text().splitlines()
    for extension, key in ((".zip", "sha256"), (".dmg", "dmgSha256")):
        name = stem + extension
        digest = hashlib.sha256((downloads / name).read_bytes()).hexdigest()
        matches = [line.split() for line in checksums if line.split()[-1:] == [name]]
        if digest != pins[key] or matches != [[digest, name]]:
            parser.error(f"Checksum mismatch for {name}. Refusing to stage.")
    if args.pages:
        shutil.rmtree(downloads)
    for name in ("index.html", "site.js", "examples.js", "desktop.js", "journey.js", "site.css", "release.js",
                 "assets/icon.png", "assets/pet-0.png",
                 "assets/pet-1.png", "Demo/PromptCast-Walkthrough.mp4",
                 "Demo/PromptCast-Walkthrough.jpg", "Demo/PromptCast.en.vtt"):
        source = docs / name
        if source.is_symlink() or not source.resolve().is_relative_to(docs.resolve()):
            parser.error(f"Unexpected file outside Docs: {name}")
        target = stage / name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(source, target)
    page = stage / "index.html"
    if args.preview:
        # Browsers may block external caption files when opened via file://.
        captions = "Demo/PromptCast.en.vtt"
        data = base64.b64encode((stage / captions).read_bytes()).decode("ascii")
        html = page.read_text().replace("<body>", "<body data-local-preview>")
        page.write_text(html.replace(captions, "data:text/vtt;base64," + data))
    else:
        # Refresh cached scripts and styles together when the page changes.
        html = page.read_text()
        for asset in ("site.css", "release.js", "site.js", "examples.js", "desktop.js", "journey.js"):
            version_id = hashlib.sha256((stage / asset).read_bytes()).hexdigest()[:10]
            html = html.replace(f'"{asset}"', f'"{asset}?v={version_id}"')
        page.write_text(html)
    stage.rename(dest)
print(f"Verified {tag}. Open {dest / 'index.html'}")
