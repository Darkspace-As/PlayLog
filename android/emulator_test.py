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


def find(label, tap=True, *, exact=False, editable=False, timeout=55):
    end = time.monotonic() + timeout
    last = []
    while time.monotonic() < end:
        time.sleep(1)
        # A cold WebView can briefly have no accessibility root after am start.
        path = '/data/local/tmp/playlog-ui.xml'
        shell('rm', '-f', path)
        try:
            shell('uiautomator', 'dump', path)
            if not shell('ls', path).strip():
                continue
            root = ElementTree.fromstring(shell('cat', path))
        except (subprocess.CalledProcessError, ElementTree.ParseError):
            continue
        last = [node.get('text', '') for node in root.iter('node')]
        for node in root.iter('node'):
            if editable and node.get('class') != 'android.widget.EditText':
                continue
            values = [node.get('text', ''), node.get('hint', '')]
            if not any(label == value if exact else label in value for value in values):
                continue
            if tap:
                a, b, c, d = map(int, re.findall(r'\d+', node.get('bounds')))
                shell('input', 'tap', (a + c) // 2, (b + d) // 2)
            return
    print(shell('logcat', '-d', '-b', 'crash', '-t', '80'))
    raise RuntimeError((label, last[:32]))


def enter_text(label, value):
    find(label, editable=True)
    time.sleep(2)
    # On a cold/loaded emulator bulk adb input can lose or repeat key events.
    # Verify the actual editable text *before* saving; retry only the typing,
    # never accept a different saved title as a successful record.
    for attempt in range(3):
        shell('input', 'keyevent', 'KEYCODE_MOVE_END', *(['KEYCODE_DEL'] * (len(value) * 2 + 4)))
        time.sleep(.5)
        for char in value:
            shell('input', 'text', char)
            time.sleep(.2)
        try:
            find(value, False, exact=True, editable=True, timeout=12)
            return
        except RuntimeError:
            if attempt==2:
                raise
            time.sleep(1)

def launch():
    # Let the launcher finish its transition after a forced stop. Starting
    # the next task during that transition can leave Home above the app.
    shell('input', 'keyevent', 'KEYCODE_HOME')
    time.sleep(4)
    for attempt in range(2):
        print(shell('am', 'start', '-W', '-a', 'android.intent.action.MAIN',
                    '-c', 'android.intent.category.LAUNCHER', '-n', package + '/.MainActivity'))
        time.sleep(6)
        crashes = shell('logcat', '-b', 'crash', '-d')
        if package in crashes:
            raise RuntimeError(crashes[-4000:])
        focus = [s for s in shell('dumpsys','window','windows').splitlines()
                 if 'mCurrentFocus' in s or 'mFocusedApp' in s]
        print('Foreground', focus)
        if any(package in line for line in focus):
            break
    find('快速记录', False)
    time.sleep(3)


adb('install', '-r', sys.argv[1])
shell('input', 'keyevent', 'KEYCODE_WAKEUP')
shell('wm', 'dismiss-keyguard')
shell('settings','put','secure','show_ime_with_hard_keyboard',0)
launch()
find('快速记录')
enter_text('游戏名称','OrbitTest')
if 'mInputShown=true' in shell('dumpsys', 'input_method'):
    shell('input', 'keyevent', 'KEYCODE_BACK')
find('保存')
time.sleep(3)
find('最近游玩')
find('OrbitTest', False)
find('关闭')
shell('am', 'force-stop', '--user', 'current', package)
for attempt in range(15):
    if not any(row.strip().endswith(' '+package) for row in shell('ps','-A').splitlines()):
        break
    time.sleep(1)
else:
    raise RuntimeError('Original app process did not stop')
launch()
find('最近游玩')
find('OrbitTest', False)
find('30 分钟', False)
find('关闭')
find('快速记录')
find('从游戏库选择')
find('OrbitTest')
find('保存')
find('与已有场次重叠', False)
find('保存')
time.sleep(2)
find('最近游玩')
find('共 2 局', False)
find('关闭')
find('设备同步')
find('添加本机账号')
enter_text('账号别名','LocalTest')
if 'mInputShown=true' in shell('dumpsys','input_method'):
    shell('input','keyevent','KEYCODE_BACK')
find('保存账号')
time.sleep(2)
find('快速记录')
find('从本机账号选择')
find('LocalTest', False)
shell('input','keyevent','KEYCODE_BACK')
find('取消')
find('设备同步')
find('本机账号与手动导入导出')
find('导出跨设备文件', False)
find('LocalTest', False)
print('APK_SMOKE_OK: native session survived restart, library selection saved, local account created and transfer panel opened')
