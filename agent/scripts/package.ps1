# Run with pwsh from Windows x64 and a Rust MSVC toolchain + C++ build tools.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
$env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS = '-C target-feature=+crt-static'
$env:CARGO_TARGET_DIR = Join-Path (Get-Location) 'target'
cargo build --release --locked --target x86_64-pc-windows-msvc
if ($LASTEXITCODE) { throw 'Native build failed' }
$stage = Join-Path $env:CARGO_TARGET_DIR 'portable'
New-Item -ItemType Directory -Path $stage | Out-Null
Copy-Item target/x86_64-pc-windows-msvc/release/playlog-agent.exe $stage
Copy-Item docs/START.txt,docs/USAGE.md $stage
$exe = Join-Path $stage 'playlog-agent.exe'
& $exe --help
if ($LASTEXITCODE) { throw 'Portable executable failed to start' }
if ((Get-AuthenticodeSignature $exe).Status -ne 'NotSigned') { throw 'Unexpected signing status' }
$revision = git rev-parse HEAD
if ($LASTEXITCODE) { throw 'Cannot identify source' }
@($revision, (rustc -V), "SHA256 $((Get-FileHash $exe).Hash)  playlog-agent.exe", 'Unsigned Windows x64 MSVC / bundled SQLite') |
    Set-Content -Encoding utf8 (Join-Path $stage 'BUILD.txt')
Get-Content (Join-Path $stage 'BUILD.txt')
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$dumpbin = & $vswhere -latest -products '*' -find 'VC\Tools\MSVC\**\bin\Hostx64\x64\dumpbin.exe' | Select-Object -First 1
if (!$dumpbin) { throw 'dumpbin not found' }
$imports = & $dumpbin /dependents $exe
if ($LASTEXITCODE -or ($imports -match '^\s*(?:VCRUNTIME|MSVCP|sqlite3|libgcc|libwinpthread|libssl|libcrypto).*\.dll')) { throw 'Check native dependencies' }
$imports | Tee-Object -FilePath (Join-Path $stage 'DEPENDENCIES.txt')
$meta = cargo metadata --filter-platform x86_64-pc-windows-msvc --format-version 1 --locked --offline | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Cannot read locked crate metadata' }
$notices = Join-Path $stage 'THIRD-PARTY.txt'
foreach ($crate in $meta.packages | Where-Object source | Sort-Object name,version) {
    "---- $($crate.name) $($crate.version)  $($crate.license)  https://crates.io/crates/$($crate.name)/$($crate.version)" |
        Add-Content -Encoding utf8 $notices
    Get-ChildItem -LiteralPath (Split-Path $crate.manifest_path) -File |
        Where-Object { $_.Name -match '^(LICENSE|COPYING|NOTICE|COPYRIGHT|UNLICENSE)' } |
        ForEach-Object { Get-Content -Raw -LiteralPath $_.FullName | Add-Content -Encoding utf8 $notices }
}
