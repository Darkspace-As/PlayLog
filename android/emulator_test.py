"""Release APK smoke on a fresh CI emulator, with synthetic data only."""
import re
import subprocess
import sys
import time
from xml.etree import ElementTree

package = 'app.darkspace.playlog.preview'


def adb(*args):
    return subprocess.check_output(['adb', *args], timeout=60, text=True)


def shell(*args):
    return adb('shell', *map(str, args))


def find(label, tap=True):
    end = time.monotonic() + 55
    last = []
    while time.monotonic() < end:
        time.sleep(1)
        shell('uiautomator', 'dump', '/sdcard/ui.xml')
        data = shell('cat', '/sdcard/ui.xml')
        if not data.startswith('<?xml'):
            continue
        root = ElementTree.fromstring(data)
        last = [node.get('text', '') for node in root.iter('node')]
        for node in root.iter('node'):
            if label not in node.get('text', ''):
                continue
            if tap:
                a, b, c, d = map(int, re.findall(r'\d+', node.get('bounds')))
                shell('input', 'tap', (a + c) // 2, (b + d) // 2)
            return
    raise RuntimeError((label, last[:32]))


def launch():
    shell('am', 'start', '-W', '-n', package + '/.MainActivity')
    find('快速记录', False)
    time.sleep(4)


adb('install', '-r', sys.argv[1])
shell('input', 'keyevent', 'KEYCODE_WAKEUP')
shell('wm', 'dismiss-keyguard')
launch()
find('快速记录')
find('游戏名称')
time.sleep(1)
shell('input', 'text', 'OrbitTest')
time.sleep(1)
if 'mInputShown=true' in shell('dumpsys', 'input_method'):
    shell('input', 'keyevent', 'KEYCODE_BACK')
find('保存')
time.sleep(3)
shell('am', 'force-stop', package)
launch()
find('最近游玩')
find('OrbitTest', False)
find('30 分钟', False)
find('关闭')
find('设备同步')
find('本机账号与手动导入导出')
find('导出跨设备文件', False)
print('APK_SMOKE_OK: native session survived restart and transfer panel opened')
