param(
    [string]$Engine=(Join-Path $PSScriptRoot '..\target\portable\playlog-agent.exe'),
    [string]$Output=(Join-Path $PSScriptRoot '..\target\single\PlayLog.exe')
)
$ErrorActionPreference='Stop'
$Engine=(Resolve-Path -LiteralPath $Engine).Path
$Output=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$cache=Join-Path $PSScriptRoot "..\target\ludusavi"
[IO.Directory]::CreateDirectory($cache) | Out-Null
function Get-VerifiedInput($name,$url,$sha) {
    $file=Join-Path $cache $name
    if(!(Test-Path -LiteralPath $file)){
        $tmp=$file+'.'+[Guid]::NewGuid().ToString('N')
        Invoke-WebRequest -Uri $url -OutFile $tmp -MaximumRetryCount 3 -RetryIntervalSec 4
        if((Get-FileHash -LiteralPath $tmp).Hash -ne $sha){throw "Unexpected upstream input $name"}
        Move-Item -LiteralPath $tmp -Destination $file
    }
    if((Get-FileHash -LiteralPath $file).Hash -ne $sha){throw "Unverified input $name"}
    return $file
}
$cli=Get-VerifiedInput "ludusavi-031.zip" "https://github.com/mtkennerly/ludusavi/releases/download/v0.31.0/ludusavi-v0.31.0-win64.zip" "F47A8AD8C708F01D2EB124704973BEFFAB205E292F5287A10FC4A101F8D68706"
$source=Get-VerifiedInput "ed36f195.yaml" "https://raw.githubusercontent.com/mtkennerly/ludusavi-manifest/ed36f19525e4ff03435b8daff7cf538cbe1f21b0/data/manifest.yaml" "105E1305A2DF2D1536D84AD7016D64187941C2F293DE6AA2B3974988D519FCED"
$compressed=$source+'.gz'
$inFile=[IO.File]::OpenRead($source)
$outFile=[IO.Compression.GZipStream]::new([IO.File]::Create($compressed),[IO.Compression.CompressionMode]::Compress)
try{$inFile.CopyTo($outFile)} finally {$outFile.Dispose();$inFile.Dispose()}
$dest=Split-Path $Output
[IO.Directory]::CreateDirectory($dest) | Out-Null
$fx="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$notices=Join-Path (Split-Path $Engine) 'THIRD-PARTY.txt'
if(!(Test-Path -LiteralPath $notices)){throw 'Run scripts/package.ps1 first to generate third-party notices'}
$versionFile=Join-Path $dest ("revision-"+[Guid]::NewGuid().ToString("N")+".cs")
$revision=(git -C $PSScriptRoot rev-parse --short=10 HEAD)
if(!$revision -or $revision -notmatch '^[a-f0-9]{10,40}$'){throw 'Unable to read commit'}
if(git -C $PSScriptRoot status --porcelain -- ..){ $revision+="-dev" }
('[assembly:System.Reflection.AssemblyVersion("0.7.0.0")] [assembly:System.Reflection.AssemblyProduct("PlayLog")] internal static class BuildIdentity { internal const string Revision="'+$revision+'"; }')| Set-Content -LiteralPath $versionFile -Encoding ascii
Push-Location $PSScriptRoot
try {
    $refs=@("$fx\WPF\PresentationFramework.dll","$fx\WPF\WindowsBase.dll","$fx\WPF\PresentationCore.dll","$fx\System.Xaml.dll","$fx\System.IO.Compression.dll","$fx\System.Web.Extensions.dll","$fx\System.Net.Http.dll","$fx\System.Windows.Forms.dll","$fx\System.Xml.Linq.dll","$fx\System.Drawing.dll")|ForEach-Object {"/r:$_"}
    & "$fx\csc.exe" /target:winexe /optimize+ /platform:x64 /nologo /codepage:65001 /warnaserror+ "/out:$Output" /win32icon:PlayLog.ico "/resource:$cli,lud-zip" "/resource:$compressed,lud-data" /resource:Ludusavi-LICENSE.txt,lud-license /resource:PlayLog.png,brand /resource:Platforms.png,platforms /resource:locations.gz,locations /resource:Manifest-LICENSE.txt,manifest-license /resource:twilight.png,twilight.png /resource:PlayLog.ico,PlayLog.ico "/resource:$Engine,agent" "/resource:$notices,licenses" /resource:../docs/USAGE.md,usage $refs $versionFile *.cs
    if ($LASTEXITCODE) { throw 'PlayLog single-file build failed' }
    Get-FileHash -LiteralPath $Engine,$Output | Format-List Hash,Path
} finally { Pop-Location; Remove-Item -LiteralPath $versionFile -ErrorAction SilentlyContinue }
