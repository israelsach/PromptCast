"""Exercise both landing page modes with an isolated browser and fake clipboard."""
from datetime import datetime, timedelta, timezone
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


def check_autoplay(browser, url, width):
    # Fast-forward one pending timeout at a time, independent of caption timing.
    page = browser.new_page(viewport={"width": width, "height": 844})
    start = datetime(2025, 1, 1, tzinfo=timezone.utc)
    page.clock.install(time=start)
    page.clock.pause_at(start + timedelta(seconds=5))
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(url) else route.abort())
    page.goto(url)
    assert page.locator('.back-tab svg:visible').count() == 6
    assert not page.locator('.disclosure, #context-note, #trace-label, .fine').count()

    def advance_to_picker():
        for _ in range(12):
            page.clock.fast_forward(5000)
            if page.is_visible('#picker'):
                break
        assert page.is_visible('#picker') and page.is_visible('#pause-tour')
        assert '312 this week' in page.inner_text('#snippet')

    height = page.locator('#playground').evaluate('el => el.offsetHeight')
    for _ in range(2):
        assert page.is_visible('#transport') and page.inner_text('#key') == '⌘ C'
        advance_to_picker()
        page.clock.fast_forward(5000)
        assert page.is_visible('#progress') and 'Claude' in page.inner_text('#writing')
        page.clock.fast_forward(5000)
        assert page.is_visible('#receipt') and '30%' in page.inner_text('#snippet')
        assert page.evaluate('document.activeElement === document.body && scrollY === 0')
        assert abs(page.locator('#playground').evaluate('el => el.offsetHeight') - height) <= 1
        page.clock.fast_forward(5000)
        assert page.is_visible('#transport')
    advance_to_picker()
    if width <= 800:
        page.clock.fast_forward(5000)
        assert page.is_visible('#progress')
        page.locator('#pause-tour').dispatch_event('click')
        page.clock.run_for(10000)
        assert page.is_visible('#picker') and '312 this week' in page.inner_text('#snippet')
    else:
        page.locator('#ask').dispatch_event('click')
        page.clock.run_for(10000)
        assert 'Codex' in page.inner_text('#receipt') and page.is_visible('#undo')
    assert not page.is_visible('#pause-tour')
    page.reload()
    page.locator('#headline').dispatch_event('click')
    page.clock.run_for(30000)
    assert page.get_attribute('#playback','aria-label') == 'Play walkthrough'
    assert page.inner_text('#counter') == '0 switches · 1 copy'
    assert not errors, errors
    page.close()


with sync_playwright() as pw:
    browser = pw.chromium.launch(channel="chrome")
    for directory in (preview, root / "Docs"):
        offline = directory == preview
        server = LoopbackServer(("127.0.0.1", 0), partial(QuietHandler, directory=str(directory)))
        Thread(target=server.serve_forever, daemon=True).start()
        url = "http://127.0.0.1:%d/" % server.server_address[1]
        check_autoplay(browser, url, 390 if offline else 1440)
        page = browser.new_page()
        page.set_default_timeout(7000)
        page.add_init_script("""Object.defineProperty(navigator, "clipboard", {value:{
            writeText: async text => { if(window.deny) throw Error(); window.copied = text; }
        }});""")
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("response", lambda r: errors.append(r.url) if r.status >= 400 else None)
        page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(url) else route.abort())
        page.emulate_media(reduced_motion='reduce')
        page.goto(url)
        assert not page.locator('#playground textarea, #playground [contenteditable]').count()
        assert page.get_attribute('#playback','aria-label') == 'Play walkthrough'
        for expected in ('codex','claude','claude','whatsapp','claude','claude','notes','slack','slack'):
            page.click('#next')
            assert page.get_attribute('.desktop','data-focus') == expected
        assert '30%' in page.inner_text('#snippet')
        assert page.inner_text('#counter') == '6 switches · 2 copies'
        assert page.evaluate('window.copied === undefined')
        page.click('#try')
        assert page.is_visible('#picker')
        assert page.evaluate('document.activeElement.dataset.run') == 'claude'
        page.keyboard.press('ArrowUp')
        assert page.evaluate('document.activeElement.dataset.run') == 'codex'
        page.keyboard.press('Escape')
        assert not page.is_visible('#picker')
        page.keyboard.press('Control+Alt+Space')
        assert page.is_visible('#picker')

        # Responsive layout, non-overlapping controls, working map on both axes.
        for size in (320, 390, 768, 800, 820, 1024, 1440):
            page.set_viewport_size({"width": size, "height": 900})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), size
            assert page.evaluate("""()=>{
                const bounds = sel => document.querySelector(sel).getBoundingClientRect();
                const menu=bounds('#picker'), text=bounds('#draft');
                return menu.left >= 0 && menu.right<=innerWidth &&
                  (menu.left >= text.right || menu.top >= text.bottom);
            }"""), size
            assert page.is_visible('#scenario') == (size<=800)
            if size <= 880:
                page.click('#menu')
                assert page.is_visible('#links')
                page.keyboard.press('Escape')
                assert not page.is_visible('#links')
            if size == 390:
                page.click('#prev-case')
                assert page.input_value('#scenario') == '6'
                page.click('#next-case')
                assert page.input_value('#scenario') == '0'
                page.select_option('#scenario','1')
                assert page.is_visible('#report')
                page.select_option('#scenario','0')
                page.click('#before')
                page.click('#playback')
                assert page.get_attribute('#before','aria-pressed')=='true'
                for expected in ('claude','claude','claude','slack','slack'):
                    page.click('#next')
                    assert page.get_attribute('.desktop','data-focus')==expected
                    assert page.locator('.work').evaluate('e=>e.getBoundingClientRect().right<0') == (expected=='claude')
                assert page.inner_text('#counter') == '2 switches · 2 copies'
                page.click('#with')
                assert page.get_attribute('#with','aria-pressed')=='true'
                assert page.is_visible('#picker')

        all_skills=set()
        for i,app in enumerate(('slack','slack','whatsapp','notes','slack','notes','slack')):
            page.click(f'[data-case="{i}"]')
            assert page.get_attribute('.desktop','data-app') == app
            assert page.is_visible('#report') == (i==1)
            original=page.inner_text('#draft')
            assert len(original)>95 and original==page.inner_text('#snippet')
            skills=page.locator('#skills button').all_inner_texts()
            assert len(skills)==4
            all_skills.update(skills)
            responses=set()
            for action in ('codex','claude',*skills):
                selector=f'[data-run="{action}"]' if action in ('codex','claude') else f'[data-skill="{action}"]'
                page.click(selector)
                page.wait_for_selector('.answered')
                answer=page.inner_text('#snippet')
                assert answer not in responses and answer!=original and page.inner_text('#draft')==answer
                responses.add(answer)
                if action in ('codex','claude'):
                    if i==0: assert '30%' in answer
                    if i==2: assert '$37.80' in answer
                if action=='Query Data': assert '480' in answer and '20%' in answer and '250 (+50)' in answer
                if i==4 and action=='Refine Text': assert 'Thanks for the heads-up' in answer
                if action=='Product Brief': assert 'Experiment' in answer
                if action=='Explain Code': assert 'original list' in answer
                if i==0 and action=='claude':
                    page.click('#rerun')
                    page.wait_for_selector('.answered')
                    assert page.inner_text('#snippet') == answer
                page.click('#undo')
                assert page.inner_text('#draft') == original
        assert len(all_skills)>=10 and not any('checklist' in s.lower() for s in all_skills)
        assert not page.locator('#demo-info').count()
        page.click('[data-case="0"]')
        page.emulate_media(reduced_motion='no-preference')
        page.click('#ask')
        page.wait_for_selector('#progress')
        page.keyboard.press('Escape')
        page.wait_for_timeout(1650)
        assert '312 this week' in page.inner_text('#snippet') and not page.is_visible('#progress')
        page.click('#invoke')
        page.click('#ask')
        page.click('[data-case="2"]')
        page.wait_for_timeout(1650)
        assert not page.locator('.answered').count() and '$126' in page.inner_text('#snippet')
        page.click('#replay')
        page.wait_for_selector('#parcel',timeout=8500)
        page.click('#try')
        assert not page.is_visible('#parcel')
        assert page.get_attribute('.desktop','data-app')=='slack'
        assert page.locator('[data-source]').count()==10 and page.locator('[data-context]').count()==10
        page.click('[data-source="whatsapp"]')
        page.click('[data-model="codex"]')
        assert '$37.80' in page.inner_text('#inbound')
        assert page.locator('#wires g.lit').count()==3
        assert page.get_attribute('[data-model="codex"]','aria-pressed')=='true'
        page.click('#layer')
        assert 'Split the Bill' in page.inner_text('#layer') and page.get_attribute('#layer','aria-pressed')=='true'
        assert '$25.20' in page.inner_text('#inbound')
        page.click('[data-source="notes"]')
        assert 'Maya' in page.inner_text('#inbound')
        page.click('[data-context="docs"]')
        assert page.get_attribute('[data-model="claude"]','aria-pressed')=='true'
        assert page.get_attribute('[data-context="docs"]','aria-pressed')=='true'
        page.click('[data-context="gmail"]')
        assert page.get_attribute('[data-model="codex"]','aria-pressed')=='true'
        assert page.get_attribute('[data-context="gmail"]','aria-pressed')=='true'
        page.click('[data-model="claude"]')
        assert not page.locator('[data-context][aria-pressed="true"]').count()
        page.click('#trace-replay')
        assert page.locator('#wires').evaluate("""w=>w.getAnimations({subtree:true}).length>=4""")
        assert page.evaluate('window.copied === undefined')
        assert not errors, errors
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
        assert page.locator("video").evaluate("""v => {
            v.textTracks[0].mode = 'showing';
            return Math.abs(v.duration - 48) < .1 && v.videoWidth === 1920 &&
                v.videoHeight === 1080 && !v.muted && v.playsInline && v.poster;
        }""")
        page.wait_for_function("document.querySelector('video').textTracks[0].cues?.length > 0")
        cues = page.locator("video").evaluate("v => [...v.textTracks[0].cues].map(c=>c.text)")
        assert 'Slack' in cues[0] and 'leaving your app' in cues[-1]
        page.locator("video").focus()
        page.keyboard.press("Escape")
        page.wait_for_function("document.querySelector('video').paused")
        assert not errors, errors
        page.close()
        server.shutdown()
        server.server_close()
        print("PASS •", directory.name, "two autoplay cycles, takeover, layout, detour, 42 whole-draft actions, animated map, shortcuts, undo, cancel, flow, managed Mac guide, prompts, clipboard fallback, release links and video.")
    browser.close()
