"""Exercise both landing page modes with an isolated browser and fake clipboard."""
from functools import partial
import hashlib
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
from socketserver import TCPServer
from threading import Thread
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parent.parent
preview = root / ".build/preview"
assert (preview / "index.html").is_file(), "Stage the offline preview first."
downloads = preview / "Downloads"
source, = downloads.glob("*.zip")
dmg, = downloads.glob("*.dmg")
digest = hashlib.sha256(source.read_bytes()).hexdigest()


class LoopbackServer(ThreadingHTTPServer):
    # An ephemeral test server needs no hostname lookup.
    server_bind = TCPServer.server_bind


class QuietHandler(SimpleHTTPRequestHandler):
    def copyfile(self, source, outputfile):
        try:
            super().copyfile(source, outputfile)
        except (BrokenPipeError, ConnectionResetError):
            if not self.path.endswith(".mp4"):
                raise  # Closing the video dialog can cancel an in-flight stream.

    def log_message(self, *args):
        pass


with sync_playwright() as pw:
    browser = pw.chromium.launch(channel="chrome")
    for directory in (preview, root / "Docs"):
        offline = directory == preview
        server = LoopbackServer(("127.0.0.1", 0), partial(QuietHandler, directory=str(directory)))
        Thread(target=server.serve_forever, daemon=True).start()
        url = "http://127.0.0.1:%d/" % server.server_address[1]
        page = browser.new_page()
        page.set_default_timeout(7000)
        page.add_init_script("""Object.defineProperty(navigator, "clipboard", {value:{
            writeText: async text => { if(window.deny) throw Error(); window.copied = text; }
        }});""")
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("response", lambda r: errors.append(r.url) if r.status >= 400 else None)
        page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(url) else route.abort())
        page.goto(url)
        for size in (320, 390, 768, 820, 1024, 1440):
            page.set_viewport_size({"width": size, "height": 900})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), size
            for item in ("mark", "answer"):
                if item == "answer":
                    page.emulate_media(reduced_motion="reduce")
                    page.click("#ask")
                    page.wait_for_selector(".answered")
                assert page.evaluate("""() => {
                    const range = document.createRange();
                    range.selectNodeContents(document.querySelector('#selection'));
                    return range.getBoundingClientRect().right < document.querySelector('.pet').getBoundingClientRect().left;
                }"""), (size, item)
            page.click("#ask")
        page.click(".corporate")
        assert page.locator("#work").evaluate("el => el.open")
        page.click("nav a[href='#install']")
        for name in ("Codex", "Claude Code"):
            page.click('[data-agent="%s"]' % name)
            prompt = page.evaluate("window.copied")
            assert prompt.startswith(name) and prompt == page.input_value("#prompt")
            assert all(part in prompt for part in (source.name, digest, "./install.sh --check", "./install.sh --install", "stop", "offline"))
            assert ("https://github.com/israelsach/PromptCast/releases/download/" in prompt) != offline
            assert page.locator(".copied").count() == 1
        page.evaluate("window.deny = true")
        page.click('[data-agent="Codex"]')
        assert page.locator("#prompt").evaluate("el => document.activeElement === el && el.selectionEnd === el.value.length")
        assert page.locator("#download").get_attribute("href").endswith(dmg.name)
        if offline:
            with page.expect_download() as event:
                page.click("#download")
            assert event.value.path().read_bytes() == dmg.read_bytes()
            assert page.is_visible("#steps")
            page.click("#steps a")
            assert not page.is_visible("#steps") and page.locator("#work").evaluate("el => el.open")
        page.click("#watch")
        page.wait_for_function("document.querySelector('video').currentTime > 0")
        page.keyboard.press("Escape")
        page.wait_for_function("document.querySelector('video').paused")
        assert not errors, errors
        page.close()
        server.shutdown()
        server.server_close()
        print("PASS •", directory.name, "layout, example, managed Mac guide, prompts, clipboard fallback, release links and video.")
    browser.close()
