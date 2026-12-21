"""Run synthetic view contracts in JavaScriptCoreGTK, without a browser or DOM."""
import ctypes as ct
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "web"
P = ct.c_void_p


def main():
    lib = ct.CDLL("libjavascriptcoregtk-4.1.so.0")

    def bind(name, result, *args):
        func = getattr(lib, name)
        func.restype, func.argtypes = result, args
        return func

    create = bind("JSGlobalContextCreate", P, P)
    close = bind("JSGlobalContextRelease", None, P)
    string = bind("JSStringCreateWithUTF8CString", P, ct.c_char_p)
    release = bind("JSStringRelease", None, P)
    evaluate = bind("JSEvaluateScript", P, P, P, P, P, ct.c_int, ct.POINTER(P))
    stringify = bind("JSValueToStringCopy", P, P, P, P)
    copy = bind("JSStringGetUTF8CString", ct.c_size_t, P, P, ct.c_size_t)
    syntax = bind("JSCheckScriptSyntax", ct.c_bool, P, P, P, ct.c_int, ct.POINTER(P))
    ctx = create(None)

    def run(name, source, check=False):
        text, url, error = string(source.encode()), string(name.encode()), P()
        try:
            if check:
                syntax(ctx, text, url, 1, ct.byref(error))
            else:
                evaluate(ctx, text, None, url, 1, ct.byref(error))
            if error.value:
                message = stringify(ctx, error, None)
                buf = ct.create_string_buffer(4096)
                copy(message, buf, len(buf))
                release(message)
                raise RuntimeError(name + " " + buf.value.decode(errors="replace"))
        finally:
            release(text)
            release(url)

    try:
        for source in ROOT.glob("*.js"):
            run(source.name, source.read_text(), True)
        run("setup", """
        var fixtureMain={},fixtureNodes={main:fixtureMain,nav:{},'#editor':{},'#sync':{}}
        var document={documentElement:{dataset:{},style:{setProperty(){}}},
          querySelector:s=>fixtureNodes[s]||null,querySelectorAll:()=>[],addEventListener(){}}
        var localStorage={},sessionStorage={},navigator={},window={addEventListener(){}}
        function setInterval(){} function scrollTo(){} function alert(m){throw Error(m)}
        """)
        for script in re.findall(r'src="/([^?]+\.js)\?', (ROOT / "index.html").read_text()):
            run(script, (ROOT / script).read_text())
        run("views", """
        function checkPanel(needle){
          if(!fixtureMain.innerHTML.includes(needle))throw Error('missing '+needle)
        }
        checkPanel('emptyAdd')
        state.data.a={id:'a',title:'Private',device:'Test',platform:'PC',start:now()-900,end:now(),rev:0}
        for(const mode of ['arena','studio','cinema','journal','stream','focus']){
          localStorage.plThemeLayout=mode
          tab=0;draw();checkPanel('quickPanel')
          editHome('edit');editHome('add','builtin.month');editHome('save');checkPanel('月回顾')
          editHome('edit');editHome('reset');editHome('save')
          tab=1;draw();checkPanel('nextGames')
          tab=2;draw();checkPanel('那年今天')
          tab=7;draw();checkPanel('yearPreview')
          if(currentImage().includes('Private'))throw Error('annual privacy')
        }
        """)
        print("PASS: JavaScriptCoreGTK syntax and six synthetic view flows (no DOM/layout)")
    finally:
        close(ctx)


if __name__ == "__main__":
    main()
