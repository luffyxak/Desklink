"""Drive the real server and native host from mobile WebKit. Use a disposable text window."""
import json
import plistlib
from pathlib import Path
import subprocess
import ssl
import tempfile
import time

from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]

def await_json(directory, name, process, timeout=20):
    until = time.monotonic() + timeout
    while time.monotonic() < until:
        path = directory / (name + ".json")
        if path.exists():
            return json.loads(path.read_text())
        if (directory / "error.json").exists():
            raise RuntimeError((directory / "error.json").read_text())
        if process.poll() is not None:
            raise RuntimeError(f"Native test stopped before {name}")
        time.sleep(0.05)
    raise TimeoutError(name)

with tempfile.TemporaryDirectory(prefix="desklink-integration-") as tmp, sync_playwright() as play:
    directory = Path(tmp)
    browser = play.webkit.launch()
    try:
        context = browser.new_context(**play.devices["iPhone 13"], ignore_https_errors=True)
        page = context.new_page()
        with subprocess.Popen([str(root / ".build/NativeSession"), tmp]) as native:
            try:
                ready = await_json(directory, "ready", native)
                url = ready["url"]
                profile = plistlib.loads((directory / "iPhone Setup/DeskLink.mobileconfig").read_bytes())
                payload, = profile["PayloadContent"]
                assert payload["PayloadType"] == "com.apple.security.root"
                assert payload["PayloadContent"] == (directory / "DeskLink.cer").read_bytes()
                # Validate this exact server identity independently using only its generated public root.
                pem = directory / "public-root.pem"
                pem.write_text(ssl.DER_cert_to_PEM_cert((directory / "DeskLink.cer").read_bytes()))
                subprocess.run(["curl", "--silent", "--show-error", "--fail", "--noproxy", "*",
                                "--cacert", str(pem), url+"/manifest.webmanifest"],
                               check=True, stdout=subprocess.DEVNULL, timeout=8)
                # This isolated browser profile has no OS-installed test root.
                errors = []
                page.on("pageerror", lambda err: errors.append(str(err)))
                page.goto(url, wait_until="domcontentloaded", timeout=10000)
                page.get_by_label("Pairing code").fill(ready["code"])
                page.get_by_role("button", name="Connect to Mac").tap()
                desktop = page.locator("#desktop")
                desktop.wait_for(state="visible", timeout=15000)
                assert desktop.evaluate("el => el.naturalWidth > 0 && el.naturalHeight > 0")
                # Sample a known painted area to prove this is the live test desktop.
                page.wait_for_function("""([x,y]) => {
                    const image = document.getElementById("desktop");
                    if (!image.complete || !image.naturalWidth) return false;
                    const c = document.createElement("canvas");
                    c.width = c.height = 1;
                    const ctx = c.getContext("2d");
                    ctx.drawImage(image, x*image.naturalWidth, y*image.naturalHeight, 1, 1, 0, 0, 1, 1);
                    const [r,g,b] = ctx.getImageData(0,0,1,1).data;
                    return r < 95 && g > 110 && b > 130 && Math.abs(b-g)<65;
                }""", arg=ready["sample"], timeout=8000)
                assert page.locator("#badge").inner_text() == "Remote control"
                assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
                print("PASS mobile WebKit pairing, live ScreenCaptureKit JPEG decode, portrait layout", flush=True)
                def tap_target(key):
                    rect = desktop.bounding_box()
                    x, y = ready[key]
                    page.touchscreen.tap(rect["x"] + rect["width"] * x, rect["y"] + rect["height"] * y)
                tap_target("button")
                assert await_json(directory, "clicked", native)["count"] == 1
                tap_target("field")
                page.get_by_label("Type on your Mac").fill("DeskLink 42")
                page.get_by_role("button", name="Send", exact=True).tap()
                page.get_by_text("Keys and shortcuts", exact=True).tap()
                page.get_by_role("button", name="Return", exact=True).tap()
                assert await_json(directory, "entered", native)["matched"]
                print("PASS native click, text entry and Return in the disposable Mac window", flush=True)
                page.set_viewport_size({"width":844,"height":390})
                assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
                page.get_by_role("button", name="Disconnect").tap()
                status = await_json(directory, "finished", native)
                assert status["paired"] and status["submitted"] and "disconnected" in status["reason"]
                assert not errors, errors
                print("PASS landscape layout, disconnect and native session teardown", flush=True)
            except Exception:
                end = directory / "finished.json"
                print("Native status during failure:", end.read_text() if end.exists() else "running" if native.poll() is None else "exited", flush=True)
                if native.poll() is None and "url" in locals():
                    probe = subprocess.run(["curl","--silent","--noproxy","*","--cacert",str(pem),"-o","/dev/null","-w","%{http_code}",url+"/"], capture_output=True, text=True, timeout=5)
                    print("HTTPS probe:", probe.returncode, probe.stdout, flush=True)
                raise
            finally:
                if native.poll() is None:
                    native.terminate()
    finally:
        browser.close()
