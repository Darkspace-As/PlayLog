from tests.python.test import *
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
 b=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox'])
 a,c=[b.new_page(viewport={'width':375,'height':812}) for i in range(2)]
 for page in [a,c]:
  page.on('pageerror',lambda e:print(e))
  page.goto(url)
  page.click('[data-tab="3"]')
  page.click('summary:text-is("高级设置")')
  page.fill('#key',server.KEY)
  page.click('#connect')
  page.wait_for_selector('text=已同步')
 a.click('#add');a.fill('[name=title]','Test Game');a.click('.primary')
 a.wait_for_timeout(250)
 c.reload();c.wait_for_selector('text=Test Game')
 assert c.evaluate('document.documentElement.scrollWidth')<=375
 assert c.evaluate('total([{start:10,end:30},{start:20,end:40}])')==30
 c.click('text=Test Game');c.fill('textarea','note');c.click('.primary')
 c.wait_for_timeout(250);a.reload();a.wait_for_selector('text=note')
 print('UI OK')
