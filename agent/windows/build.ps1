param(
    [string]$Engine=(Join-Path $PSScriptRoot '..\target\portable\playlog-agent.exe'),
    [string]$Output=(Join-Path $PSScriptRoot '..\target\single\PlayLog.exe')
)
$ErrorActionPreference='Stop'
$Engine=(Resolve-Path -LiteralPath $Engine).Path
$Output=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$dest=Split-Path $Output
[IO.Directory]::CreateDirectory($dest) | Out-Null
$fx="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$notices=Join-Path (Split-Path $Engine) 'THIRD-PARTY.txt'
if(!(Test-Path -LiteralPath $notices)){throw 'Run scripts/package.ps1 first to generate third-party notices'}
$versionFile=Join-Path $dest ("revision-"+[Guid]::NewGuid().ToString("N")+".cs")
$revision=(git -C $PSScriptRoot rev-parse --short=10 HEAD)
if(!$revision -or $revision -notmatch '^[a-f0-9]{10,40}$'){throw 'Unable to read commit'}
if(git -C $PSScriptRoot status --porcelain -- ..){ $revision+="-dev" }
('[assembly:System.Reflection.AssemblyVersion("0.5.0.0")] [assembly:System.Reflection.AssemblyProduct("PlayLog")] internal static class BuildIdentity { internal const string Revision="'+$revision+'"; }')| Set-Content -LiteralPath $versionFile -Encoding ascii
Push-Location $PSScriptRoot
try {
    $refs=@("$fx\WPF\PresentationFramework.dll","$fx\WPF\WindowsBase.dll","$fx\WPF\PresentationCore.dll","$fx\System.Xaml.dll","$fx\System.Web.Extensions.dll","$fx\System.Net.Http.dll","$fx\System.Windows.Forms.dll","$fx\System.Xml.Linq.dll","$fx\System.Drawing.dll")|ForEach-Object {"/r:$_"}
    & "$fx\csc.exe" /target:winexe /optimize+ /platform:x64 /nologo /codepage:65001 /warnaserror+ "/out:$Output" /win32icon:PlayLog.ico /resource:PlayLog.png,brand /resource:Platforms.png,platforms /resource:locations.gz,locations /resource:Manifest-LICENSE.txt,manifest-license /resource:twilight.png,twilight.png /resource:PlayLog.ico,PlayLog.ico "/resource:$Engine,agent" "/resource:$notices,licenses" /resource:../docs/USAGE.md,usage $refs $versionFile *.cs
    if ($LASTEXITCODE) { throw 'PlayLog single-file build failed' }
    Get-FileHash -LiteralPath $Engine,$Output | Format-List Hash,Path
} finally { Pop-Location; Remove-Item -LiteralPath $versionFile -ErrorAction SilentlyContinue }
