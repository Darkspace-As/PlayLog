"""Windows managed save journey. Disposable profile and one private synthetic HKCU key."""
import os, sys, tempfile, shutil, subprocess as sp
from pathlib import Path

fx=Path(os.environ["WINDIR"])/"Microsoft.NET/Framework64/v4.0.30319"
with tempfile.TemporaryDirectory(prefix="PL-Vault-") as base:
    d=Path(base)
    app=d/'PlayLog.exe'
    shutil.copyfile(sys.argv[1],app)
    (d/'synthetic-test').touch()
    refs=['WPF/PresentationFramework','WPF/PresentationCore','WPF/WindowsBase','System.Xaml','System.Web.Extensions']
    sp.run([fx/'csc.exe','/platform:x64','/nologo','/codepage:65001','/out:'+str(d/'Managed.exe'),'/r:'+str(app),*['/r:'+str(fx/(name+'.dll')) for name in refs],Path(__file__).with_name('Managed.cs')],check=True)
    sp.run([d/'Managed.exe'],env=dict(os.environ,LOCALAPPDATA=base),check=True,timeout=240)
