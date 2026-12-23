param([string]$Root=(Join-Path $PSScriptRoot '..'))
$ErrorActionPreference='Stop'
$path=Join-Path $Root 'scripts\auto-launch-dream-skin.ps1'
$source=[IO.File]::ReadAllText($path)
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw $errors}
foreach($name in @('New-DreamSkinAutoLaunchMachine','Copy-DreamSkinAutoLaunchMachine','Invoke-DreamSkinAutoLaunchTransition')){
 $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
 . ([scriptblock]::Create($definition.Extent.Text))
}
$baseline=$ast.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$startupBaselineActive'},$true)
foreach($mode in @(@($false,$false,$true),@($true,$false,$false),@($true,$true,$true))){
 $TakeOverStartupSession=$mode[0];$ProtectCurrentSession=$mode[1]
 $baselineScanComplete=$false;$nowMilliseconds=0;$StartupBaselineMilliseconds=10000
 . ([scriptblock]::Create($baseline.Extent.Text))
 $state=New-DreamSkinAutoLaunchMachine -ProtectRequested $ProtectCurrentSession
 $first=Invoke-DreamSkinAutoLaunchTransition -State $state -ObservationSucceeded $true -ProcessCount 1 -StartupBaselineActive $startupBaselineActive -NowMilliseconds 0 -GraceMilliseconds 1000
 $second=Invoke-DreamSkinAutoLaunchTransition -State $first.State -ObservationSucceeded $true -ProcessCount 1 -StartupBaselineActive $startupBaselineActive -NowMilliseconds 1500 -GraceMilliseconds 1000
 if($mode[2]){if($second.Action -ne 'none' -or -not $second.State.ProtectionArmed){throw 'Existing-session protection lost'}}
 else {if($second.Action -ne 'restart'){throw 'Explicit login takeover failed to handle already-restored Codex'}}
}
Write-Output 'PASS: explicit login takeover handles restored sessions; default and explicit protection remain safe.'

# Use the actual default and verify that intermediate renderer events neither
# move the deadline nor bypass debug-intent and one-shot protections.
$grace = [int]($ast.ParamBlock.Parameters | Where-Object {
  $_.Name.VariablePath.UserPath -eq 'GracePeriodMilliseconds'
}).DefaultValue.Value
if ($grace -ne 400) { throw 'Unexpected default grace duration.' }
$state = New-DreamSkinAutoLaunchMachine -ProtectRequested $false
$first = Invoke-DreamSkinAutoLaunchTransition -State $state -ObservationSucceeded $true -ProcessCount 1 -NowMilliseconds 100 -GraceMilliseconds $grace
$early = Invoke-DreamSkinAutoLaunchTransition -State $first.State -ObservationSucceeded $true -ProcessCount 4 -NowMilliseconds 499 -GraceMilliseconds $grace
$ready = Invoke-DreamSkinAutoLaunchTransition -State $early.State -ObservationSucceeded $true -ProcessCount 5 -NowMilliseconds 500 -GraceMilliseconds $grace
$again = Invoke-DreamSkinAutoLaunchTransition -State $ready.State -ObservationSucceeded $true -ProcessCount 1 -NowMilliseconds 1200 -GraceMilliseconds $grace
$debug = Invoke-DreamSkinAutoLaunchTransition -State $early.State -ObservationSucceeded $true -ProcessCount 5 -NowMilliseconds 500 -HasDebugIntent $true -GraceMilliseconds $grace
if ($early.Action -ne 'none' -or $early.State.GraceStartedAtMilliseconds -ne 100 -or
    $ready.Action -ne 'restart' -or $again.Action -ne 'none' -or
    $debug.Action -ne 'none' -or -not $debug.State.Suppressed) {
  throw 'The short grace period failed its boundary or one-shot checks.'
}
Write-Output 'PASS: the 400 ms grace preserves the one-shot and debug-session guards.'
