"""Two independent Chromium sessions against a synthetic, loopback-only archive.

Run python -m tests.integration.smoke with Playwright. CHROMIUM_PATH may
point to a local Chromium-compatible browser instead of the bundled build.
Add --parallel for 12 independent runs with up to three active at a time.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
import subprocess
import sys

from playwright.sync_api import expect, sync_playwright


def save(page, url):
    with page.expect_response(lambda response: response.url == url + "/events"
                              and response.request.method == "POST") as posted:
        page.locator("#editor button.primary").click()
    assert posted.value.ok, posted.value.status
    # A previous "synced" label can still be visible while this POST and
    # the subsequent profile and shelf reads are being processed.
    page.wait_for_function("() => !busy")
    expect(page.locator("#sync")).to_have_text("已同步")


def reload_synced(page, url):
    # /events can populate the record list well before the whole refresh
    # finishes. Do not edit or close this page while its GETs are pending.
    with page.expect_response(lambda response: response.url == url + "/personal/shelves"
                              and response.request.method == "GET") as shelves:
        page.reload()
    assert shelves.value.ok, shelves.value.status
    page.wait_for_function("() => !busy")
    expect(page.locator("#sync")).to_have_text("已同步")


def run():
    from tests.python.test import server, url

    errors = []
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.environ.get("CHROMIUM_PATH"))
        try:
            # Separate contexts keep local storage, Web Locks and caches independent.
            first, second = [browser.new_page(viewport={"width": 375, "height": 812})
                             for _ in range(2)]
            for page in (first, second):
                page.on("pageerror", lambda error: errors.append(str(error)))
                page.set_default_timeout(12000)
                page.on("requestfailed", lambda request: errors.append(request.failure)
                        if request.resource_type in ("script", "stylesheet") else None)
                page.on("response", lambda response: errors.append(response.status)
                        if response.request.resource_type in ("script", "stylesheet") and response.status >= 400 else None)
                page.goto(url)
                if errors:
                    raise RuntimeError(f"LOAD: script or stylesheet delivery failed: {errors}")
                page.locator('nav [data-tab="3"]').click()
                page.locator('[data-profile-pane="sync"]').first.click()
                page.locator("#key").fill(server.KEY)
                page.locator("#connect").click()
                expect(page.locator("#sync")).to_have_text("已同步")
                expect(page.locator("nav")).to_be_hidden()
                page.locator('[data-profile-pane="home"]').click()
                page.locator('nav [data-tab="0"]').click()

            first.locator("#add").click()
            first.locator('#editor [name="title"]').fill("Synthetic Game")
            save(first, url)
            reload_synced(second, url)
            record = second.locator(".sessionRow").filter(has_text="Synthetic Game")
            expect(record).to_have_count(1)
            assert second.evaluate("document.documentElement.scrollWidth") <= 375
            assert second.evaluate("total([{start:10,end:30},{start:20,end:40}])") == 30
            record.click()
            second.locator('#editor textarea[name="note"]').fill("Synthetic note")
            save(second, url)
            reload_synced(first, url)
            updated = first.locator(".sessionRow").filter(has_text="Synthetic Game")
            expect(updated).to_have_count(1)
            expect(updated).to_contain_text("Synthetic note")
            assert not errors, errors
            print("PASS: two isolated 375 px sessions, upload, overlap, note round trip and one record")
        finally:
            browser.close()


def separate_archive(_):
    # A separate interpreter gives each trial a private loopback server and database.
    completed = subprocess.run(
        [sys.executable, "-W", "always::ResourceWarning", "-m", "tests.integration.smoke"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
    )
    output = completed.stdout
    success = completed.returncode == 0 and b"PASS: two isolated" in output
    if not success or any(warning in output for warning in
                          (b"ResourceWarning", b"Traceback", b"WinError", b"Exception ignored")):
        sys.stderr.buffer.write(output)
        return False
    return True


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--parallel", action="store_true")
    if parser.parse_args().parallel:
        with ThreadPoolExecutor(max_workers=3) as pool:
            outcomes = list(pool.map(separate_archive, range(12)))
        print(f"Two-session checks passed: {sum(outcomes)}/{len(outcomes)}")
        sys.exit(0 if all(outcomes) else 1)
    run()
