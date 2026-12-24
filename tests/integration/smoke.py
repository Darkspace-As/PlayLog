"""Two independent Chromium sessions against a synthetic, loopback-only archive.

Run python -m tests.integration.smoke with Playwright. CHROMIUM_PATH may
point to a local Chromium-compatible browser instead of the bundled build.
"""
import os

from playwright.sync_api import expect, sync_playwright

from tests.python.test import server, url


def save(page):
    with page.expect_response(lambda response: response.url == url + "/events"
                              and response.request.method == "POST") as posted:
        page.locator("#editor button.primary").click()
    assert posted.value.ok, posted.value.status
    expect(page.locator("#sync")).to_have_text("已同步")


def run():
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
                page.goto(url)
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
            save(first)
            second.reload()
            record = second.locator(".sessionRow").filter(has_text="Synthetic Game")
            expect(record).to_have_count(1)
            assert second.evaluate("document.documentElement.scrollWidth") <= 375
            assert second.evaluate("total([{start:10,end:30},{start:20,end:40}])") == 30
            record.click()
            second.locator('#editor textarea[name="note"]').fill("Synthetic note")
            save(second)
            first.reload()
            updated = first.locator(".sessionRow").filter(has_text="Synthetic Game")
            expect(updated).to_have_count(1)
            expect(updated).to_contain_text("Synthetic note")
            assert not errors, errors
            print("PASS: two isolated 375 px sessions, upload, overlap, note round trip and one record")
        finally:
            browser.close()


if __name__ == "__main__":
    run()
