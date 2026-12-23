param([string]$Root = (Join-Path $PSScriptRoot '..'))
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
. (Join-Path $Root 'scripts\common-windows.ps1')

# Match the XML adapter returned by Get-AppxPackageManifest, including the
# namespace on Parameters. No Store activation or process control is needed.
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('yuuka-manifest-' + [guid]::NewGuid().ToString('N'))
$exe = Join-Path $fixture 'app\ChatGPT.exe'
$package = [pscustomobject]@{
  Name='OpenAI.Codex'; InstallLocation=$fixture; Version=[version]'99.0.0.1'
  PackageFamilyName='OpenAI.Codex_2p2nqsd0c76g0'
  PackageFullName='OpenAI.Codex_99.0.0.1_x64__2p2nqsd0c76g0'
  SignatureKind='Store'; IsDevelopmentMode=$false
}
$app = '<Application Id="App" Executable="app/ChatGPT.exe" EntryPoint="Windows.FullTrustApplication"/>'
$secondary = '<Application Id="Skydive" Executable="app\ChatGPT.exe" EntryPoint="Windows.FullTrustApplication" u:Parameters="--open-skydive"/>'
$other = '<Application Id="Helper" Executable="app/resources/helper.exe"/>'
function Test-StoreEntry([string]$Entries, [string]$ExpectedId) {
  $manifest = [xml]('<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10" xmlns:u="http://schemas.microsoft.com/appx/manifest/uap/windows10/10"><Applications>' + $Entries + '</Applications></Package>')
  $install = ConvertTo-DreamSkinCodexInstall -Package $package -Manifest $manifest
  if ($ExpectedId) {
    if (-not $install -or $install.AppUserModelId -cne ($package.PackageFamilyName + '!' + $ExpectedId) -or
        $install.Executable -ine $exe) { throw "Expected primary entry $ExpectedId for $Entries" }
  } elseif ($null -ne $install) { throw "Unexpected launch target for $Entries" }
}
try {
  $null = New-Item -ItemType Directory -Path (Split-Path -Parent $exe) -Force
  [IO.File]::WriteAllBytes($exe, [byte[]]@())
  Test-StoreEntry ($app + $other) 'App'
  Test-StoreEntry ($app.Replace('Id="App"', 'Id="Legacy"')) 'Legacy'
  Test-StoreEntry ($app + $secondary + $other) 'App'
  Test-StoreEntry ($secondary + $other + $app) 'App'
  Test-StoreEntry ($secondary + $other) ''
  Test-StoreEntry ($app + $app) ''
  Test-StoreEntry ($app + $secondary.Replace('Skydive','Unexpected')) ''
  Test-StoreEntry ($app + $secondary.Replace('--open-skydive','--unknown')) ''
  Test-StoreEntry ($app + $secondary.Replace('u:Parameters','Parameters')) ''
  Test-StoreEntry ($app.Replace('Id="App"', 'Id="App" u:Parameters="--unexpected"') + $secondary) ''
  Test-StoreEntry ($app + $secondary + $secondary) ''
  Test-StoreEntry ($app.Replace('app/ChatGPT.exe','other/ChatGPT.exe') + $secondary) ''
  $package.IsDevelopmentMode = $true
  Test-StoreEntry ($app + $secondary) ''
  $package.IsDevelopmentMode = $false
  $package.SignatureKind = 'Developer'
  Test-StoreEntry ($app + $secondary) ''
  Write-Output 'PASS: primary Store app, dual-entry ordering, unknown ambiguity and non-Store rejection.'
} finally {
  if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
  [IO.Directory]::Delete((Split-Path -Parent $exe))
  [IO.Directory]::Delete($fixture)
}
