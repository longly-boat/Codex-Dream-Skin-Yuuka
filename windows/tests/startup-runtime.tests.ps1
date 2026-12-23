param([Parameter(Mandatory = $true)][string]$Root)
$ErrorActionPreference = 'Stop'
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('yuuka-startup-' + [guid]::NewGuid().ToString('N'))
$scripts = Join-Path $fixture 'scripts'
$nodeDir = Join-Path $fixture 'runtime\node'
$exe = Join-Path $nodeDir 'node.exe'
function Assert-Rejected([scriptblock]$Action) {
  try { & $Action | Out-Null } catch { return }
  throw 'Unexpectedly accepted an unsafe startup operation.'
}
try {
  [void][IO.Directory]::CreateDirectory($scripts)
  [void][IO.Directory]::CreateDirectory($nodeDir)
  foreach ($name in @('common-windows.ps1','config-utf8.ps1','theme-windows.ps1')) {
    Copy-Item -LiteralPath (Join-Path $Root "scripts\$name") -Destination $scripts
  }
  . (Join-Path $scripts 'common-windows.ps1')
  . (Join-Path $scripts 'theme-windows.ps1')
  # An inert fixture file exercises the lifetime of the read handle only.
  # Runtime publisher, version and Unicode probes have separate tests.
  $script:checks = 0
  $script:reject = $false
  function Get-DreamSkinValidatedNodeRuntime {
    param([string]$Path)
    $script:checks++
    if ($script:reject) { throw 'Rejected test image' }
    return [pscustomobject]@{Path=$Path; Major=22; Version='22.0.0'}
  }
  Enter-DreamSkinStartupNode
  if ($null -ne $script:DreamSkinStartupNode) { throw 'PATH fallback was pinned.' }
  [IO.File]::WriteAllText($exe, 'inert')
  Enter-DreamSkinStartupNode
  try {
    $runtime = Get-DreamSkinNodeRuntime
    $runtime.Path = 'changed'
    if ((Get-DreamSkinNodeRuntime).Path -ne $exe -or $script:checks -ne 1) {
      throw 'Startup did not reuse the same validated image safely.'
    }
    Assert-Rejected { Get-DreamSkinNodeRuntime -MinimumMajor 23 }
    Assert-Rejected { [IO.File]::WriteAllText($exe, 'changed') }
    Assert-Rejected { [IO.File]::Move($exe, "$exe.moved") }
    Assert-Rejected { Enter-DreamSkinStartupNode }
  } finally { Exit-DreamSkinStartupNode }
  [IO.File]::WriteAllText($exe, 'replacement')
  $script:reject = $true
  Assert-Rejected { Enter-DreamSkinStartupNode }
  if ($script:checks -ne 2 -or $null -ne $script:DreamSkinStartupNode) {
    throw 'Trust leaked into a subsequent startup.'
  }
  [IO.File]::WriteAllText($exe, 'released after exception')

  $script:ownerPath = 'C:\SyntheticPackage\app\ChatGPT.exe'
  $script:ownerSession = 4
  $script:ownerCalls = 0
  function Get-DreamSkinPortListeners {
    param($Port)
    [pscustomobject]@{ LocalAddress='127.0.0.1'; OwningProcess=1234 }
  }
  function Get-Process {
    [CmdletBinding()] param([int]$Id)
    if ($Id -ne 1234) { throw 'Looked up a different process.' }
    $script:ownerCalls++
    $p = [pscustomobject]@{ Path=$script:ownerPath; SessionId=$script:ownerSession }
    $p | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    $p
  }
  function Get-CimInstance {
    [CmdletBinding()] param($ClassName, $Filter)
    if ($Filter -ne 'ProcessId = 1234') { throw 'Unexpected CIM query.' }
    [pscustomobject]@{ SessionId=4; ExecutablePath='C:\SyntheticPackage\app\ChatGPT.exe' }
  }
  $bound = @{ Port=9335; Codex=[pscustomobject]@{Executable=$script:ownerPath}; ExpectedProcessId=1234; ExpectedSessionId=4 }
  if (-not (Test-DreamSkinCodexPortOwner @bound)) { throw 'The verified owner was rejected.' }
  $script:ownerSession = 7
  if (Test-DreamSkinCodexPortOwner @bound) { throw 'Accepted a different session.' }
  $script:ownerSession = 4
  $script:ownerPath = 'C:\Different\ChatGPT.exe'
  if (Test-DreamSkinCodexPortOwner @bound) { throw 'Accepted a different executable.' }
  $script:ownerPath = $null
  if (-not (Test-DreamSkinCodexPortOwner @bound)) { throw 'The CIM fallback failed.' }
  $bound.ExpectedProcessId = 1235
  if ((Test-DreamSkinCodexPortOwner @bound) -or $script:ownerCalls -ne 4) {
    throw 'An unexpected PID was accepted or owner evidence was cached.'
  }
  Write-Host 'PASS: operation-scoped Node verification, handle release and live bound port owner checks.'
} finally {
  if ([IO.Path]::GetDirectoryName($fixture) -ne [IO.Path]::GetTempPath().TrimEnd('\') -or
      [IO.Path]::GetFileName($fixture) -notmatch '^yuuka-startup-[a-f0-9]{32}$') { throw 'Unsafe fixture path.' }
  Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
}
