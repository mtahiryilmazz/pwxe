#Requires -Version 5.1
<#
.SYNOPSIS
  Integration test suite for pwxe InProcess hosting mode (-HostMode InProcess / -InProcess).
#>
[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $scriptDir
$buildScript = Join-Path $repoRoot 'scripts\PwX-Build.ps1'
$sample = Join-Path $repoRoot 'tests\samples\hello.ps1'
$outDir = Join-Path $repoRoot 'artifacts\test-results\inproc_suite'

if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
New-Item -ItemType Directory -Path $outDir | Out-Null

$results = New-Object System.Collections.Generic.List[object]

function Assert-Test {
    param([string]$Id, [string]$Name, [bool]$Pass, [string]$Detail)
    $results.Add([pscustomobject]@{
        Test   = $Id
        Name   = $Name
        Result = if ($Pass) { 'PASS' } else { 'FAIL' }
        Detail = $Detail
    })
}

# 1. PS51 InProcess Basic Build & Run
$exe1 = Join-Path $outDir 'inproc_basic.exe'
$res1 = & $buildScript -Source $sample -Output $exe1 -Target PS51 -HostMode InProcess -Force
Assert-Test 'T-INP-01' 'PS51 builds with -HostMode InProcess' ($res1.Success -and (Test-Path -LiteralPath $exe1)) "Size: $($res1.OutputSize)"

$out1 = & $exe1 -Message 'PwX InProcess Live' -Code 17
$code1 = $LASTEXITCODE
$pass1 = ($code1 -eq 17) -and ($out1 -join ' ' -match 'PwX InProcess Live') -and ($out1 -join ' ' -match 'ğüşıöçĞÜŞİÖÇ')
Assert-Test 'T-INP-02' 'PS51 InProcess executes with args, exit code, and unicode' $pass1 "ExitCode: $code1"

# 2. PS51 InProcess with EncryptPayload
$exe2 = Join-Path $outDir 'inproc_enc.exe'
$res2 = & $buildScript -Source $sample -Output $exe2 -Target PS51 -InProcess -EncryptPayload -Force
Assert-Test 'T-INP-03' 'PS51 InProcess builds with -EncryptPayload' ($res2.Success -and (Test-Path -LiteralPath $exe2)) "Size: $($res2.OutputSize)"

$out2 = & $exe2 -Message 'Encrypted InProcess' -Code 25
$code2 = $LASTEXITCODE
$pass2 = ($code2 -eq 25) -and ($out2 -join ' ' -match 'Encrypted InProcess')
Assert-Test 'T-INP-04' 'PS51 InProcess encrypted executes and returns exit code' $pass2 "ExitCode: $code2"

# 3. PS51 InProcess GUI Mode
$guiSample = Join-Path $repoRoot 'tests\samples\gui-edge.ps1'
$exe3 = Join-Path $outDir 'inproc_gui.exe'
$res3 = & $buildScript -Source $guiSample -Output $exe3 -Target PS51 -HostMode InProcess -Mode Gui -Force
Assert-Test 'T-INP-05' 'PS51 InProcess builds in Gui mode' ($res3.Success -and (Test-Path -LiteralPath $exe3)) "Size: $($res3.OutputSize)"

$p = Start-Process -FilePath $exe3 -ArgumentList '-Code 19' -PassThru -WindowStyle Hidden
$p.WaitForExit(10000) | Out-Null
$code3 = $p.ExitCode
Assert-Test 'T-INP-06' 'PS51 InProcess GUI executes and exits with code' ($code3 -eq 19) "ExitCode: $code3"

# 4. ExecutionPolicy.Bypass + unsigned dot-sourced script (T-INP-07)
$helperPs1 = Join-Path $outDir 'unsigned_helper.ps1'
[IO.File]::WriteAllText($helperPs1, "Write-Output 'DOT_SOURCE_OK'`r`n", (New-Object Text.UTF8Encoding($true)))
$bypassScript = Join-Path $outDir 't_bypass.ps1'
[IO.File]::WriteAllText($bypassScript, "param([string]`$Helper)`r`nWrite-Output ('EP=' + (Get-ExecutionPolicy))`r`n. `$Helper`r`nexit 0`r`n", (New-Object Text.UTF8Encoding($true)))
$exeBypass = Join-Path $outDir 'inproc_bypass.exe'
$resBypass = & $buildScript -Source $bypassScript -Output $exeBypass -Target PS51 -HostMode InProcess -Force
$outBypass = (& $exeBypass -Helper $helperPs1 | Out-String)
$codeBypass = $LASTEXITCODE
$pass7 = $resBypass.Success -and ($codeBypass -eq 0) -and ($outBypass -match 'EP=Bypass') -and ($outBypass -match 'DOT_SOURCE_OK')
Assert-Test 'T-INP-07' 'PS51 InProcess sets ExecutionPolicy Bypass' $pass7 "ExitCode: $codeBypass"

# 5. Live stdout/stderr streaming before exit (T-INP-08)
$streamScript = Join-Path $outDir 't_stream.ps1'
[IO.File]::WriteAllText($streamScript, "Write-Output 'STREAM_OUT_1'`r`nWrite-Error 'STREAM_ERR_1'`r`nStart-Sleep -Milliseconds 1200`r`nWrite-Output 'STREAM_OUT_2'`r`nexit 0`r`n", (New-Object Text.UTF8Encoding($true)))
$exeStream = Join-Path $outDir 'inproc_stream.exe'
$resStream = & $buildScript -Source $streamScript -Output $exeStream -Target PS51 -HostMode InProcess -Force

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $exeStream
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$proc = New-Object System.Diagnostics.Process
$proc.StartInfo = $psi

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$timeState = [hashtable]::Synchronized(@{ Out1 = -1L; Err1 = -1L; Out2 = -1L; OutLines = (New-Object System.Collections.Generic.List[string]); ErrLines = (New-Object System.Collections.Generic.List[string]) })
$outEvt = Register-ObjectEvent -InputObject $proc -EventName OutputDataReceived -Action {
    $d = $EventArgs.Data
    if ($null -ne $d) {
        $Event.MessageData.State.OutLines.Add($d)
        if ($d -match 'STREAM_OUT_1' -and $Event.MessageData.State.Out1 -lt 0) { $Event.MessageData.State.Out1 = $Event.MessageData.Sw.ElapsedMilliseconds }
        if ($d -match 'STREAM_OUT_2' -and $Event.MessageData.State.Out2 -lt 0) { $Event.MessageData.State.Out2 = $Event.MessageData.Sw.ElapsedMilliseconds }
    }
} -MessageData @{ State = $timeState; Sw = $sw }
$errEvt = Register-ObjectEvent -InputObject $proc -EventName ErrorDataReceived -Action {
    $d = $EventArgs.Data
    if ($null -ne $d) {
        $Event.MessageData.State.ErrLines.Add($d)
        if ($d -match 'STREAM_ERR_1' -and $Event.MessageData.State.Err1 -lt 0) { $Event.MessageData.State.Err1 = $Event.MessageData.Sw.ElapsedMilliseconds }
    }
} -MessageData @{ State = $timeState; Sw = $sw }

try {
    $null = $proc.Start()
    $proc.BeginOutputReadLine()
    $proc.BeginErrorReadLine()
    while (-not $proc.HasExited -and $sw.ElapsedMilliseconds -lt 15000) {
        Start-Sleep -Milliseconds 30
    }
    $exited = $proc.HasExited
    if ($exited) { $proc.WaitForExit() }
    $exitMs = $sw.ElapsedMilliseconds
    Start-Sleep -Milliseconds 100
    $deltaOut = $exitMs - $timeState.Out1
    $deltaErr = $exitMs - $timeState.Err1
    $pass8 = $resStream.Success -and $exited -and ($proc.ExitCode -eq 0) -and ($timeState.Out1 -ge 0) -and ($timeState.Err1 -ge 0) -and ($timeState.Out2 -ge 0) -and ($deltaOut -ge 600) -and ($deltaErr -ge 600)
    Assert-Test 'T-INP-08' 'PS51 InProcess live-streams stdout and stderr before exit' $pass8 "Out1=$($timeState.Out1)ms Err1=$($timeState.Err1)ms Exit=${exitMs}ms"
}
finally {
    Unregister-Event -SourceIdentifier $outEvt.Name -ErrorAction SilentlyContinue
    Unregister-Event -SourceIdentifier $errEvt.Name -ErrorAction SilentlyContinue
    Remove-Job -Id $outEvt.Id, $errEvt.Id -Force -ErrorAction SilentlyContinue
    $proc.Dispose()
}

# 6. UI streams (Write-Host color, Write-Verbose, Write-Debug, Write-Warning, Write-Progress) & suppression (T-INP-09..11)
$uiScript = Join-Path $outDir 't_ui_streams.ps1'
[IO.File]::WriteAllText($uiScript, @"
`$VerbosePreference = 'Continue'
`$DebugPreference = 'Continue'
Write-Host 'HOST_GREEN' -ForegroundColor Green -BackgroundColor Black
Write-Verbose 'V_MSG'
Write-Debug 'D_MSG'
Write-Warning 'W_MSG'
Write-Progress -Activity 'P_ACT' -Status 'P_ST' -PercentComplete 50
Write-Progress -Activity 'P_ACT' -Completed
exit 0
"@, (New-Object Text.UTF8Encoding($true)))

$exeUiConsole = Join-Path $outDir 'inproc_ui_console.exe'
$resUiConsole = & $buildScript -Source $uiScript -Output $exeUiConsole -Target PS51 -HostMode InProcess -Force
$outUiConsole = (& $exeUiConsole 2>&1 | Out-String)
$codeUiConsole = $LASTEXITCODE
$pass9 = $resUiConsole.Success -and ($codeUiConsole -eq 0) -and
         ($outUiConsole -match 'HOST_GREEN') -and
         ($outUiConsole -match 'VERBOSE: V_MSG') -and
         ($outUiConsole -match 'DEBUG: D_MSG') -and
         ($outUiConsole -match '\[UYARI\] W_MSG')
Assert-Test 'T-INP-09' 'PS51 InProcess UI emits colored host, verbose, debug, warning streams' $pass9 "ExitCode: $codeUiConsole"

$exeUiNoOut = Join-Path $outDir 'inproc_ui_noout.exe'
$resUiNoOut = & $buildScript -Source $uiScript -Output $exeUiNoOut -Target PS51 -HostMode InProcess -NoOutput $true -Force
$outUiNoOut = (& $exeUiNoOut 2>&1 | Out-String).Trim()
$codeUiNoOut = $LASTEXITCODE
$pass10 = $resUiNoOut.Success -and ($codeUiNoOut -eq 0) -and [string]::IsNullOrEmpty($outUiNoOut)
Assert-Test 'T-INP-10' 'PS51 InProcess -NoOutput suppresses all console UI streams' $pass10 "ExitCode: $codeUiNoOut OutLen: $($outUiNoOut.Length)"

$exeUiGui = Join-Path $outDir 'inproc_ui_gui.exe'
$resUiGui = & $buildScript -Source $uiScript -Output $exeUiGui -Target PS51 -HostMode InProcess -Mode Gui -Force
$psiGui = New-Object System.Diagnostics.ProcessStartInfo
$psiGui.FileName = $exeUiGui
$psiGui.UseShellExecute = $false
$psiGui.RedirectStandardOutput = $true
$psiGui.RedirectStandardError = $true
$psiGui.CreateNoWindow = $true
$pGui = [System.Diagnostics.Process]::Start($psiGui)
$gStdOut = $pGui.StandardOutput.ReadToEnd()
$gStdErr = $pGui.StandardError.ReadToEnd()
$null = $pGui.WaitForExit(10000)
$pass11 = $resUiGui.Success -and ($pGui.ExitCode -eq 0) -and [string]::IsNullOrEmpty($gStdOut.Trim()) -and [string]::IsNullOrEmpty($gStdErr.Trim())
Assert-Test 'T-INP-11' 'PS51 InProcess PWX_GUI suppresses console/UI output' $pass11 "ExitCode: $($pGui.ExitCode)"
$pGui.Dispose()

# 7. PWX_GUI prompt NotSupportedException & PWX_ERROR_LOG with -TestHooks (T-INP-12..15)
$promptScript = Join-Path $outDir 't_gui_prompts.ps1'
[IO.File]::WriteAllText($promptScript, @"
param([string]`$Action = 'Throw')
switch (`$Action) {
    'ReadHost'     { Read-Host 'Name' }
    'Credential'   { Get-Credential }
    'Choice'       { `$Host.UI.PromptForChoice('Title', 'Msg', [System.Management.Automation.Host.ChoiceDescription[]]@('&Yes','&No'), 0) }
    'NestedPrompt' { `$Host.EnterNestedPrompt() }
    'Throw'        { throw 'inproc-boom' }
}
"@, (New-Object Text.UTF8Encoding($true)))

$exePrompts = Join-Path $outDir 'inproc_gui_prompts.exe'
$resPrompts = & $buildScript -Source $promptScript -Output $exePrompts -Target PS51 -HostMode InProcess -Mode Gui -TestHooks -Force
$errLogFile = Join-Path $outDir 'inproc-gui-error.log'

function Invoke-GuiPromptCase([string]$Action) {
    Remove-Item -LiteralPath $errLogFile -Force -ErrorAction SilentlyContinue
    $env:PWX_ERROR_LOG = $errLogFile
    try {
        $procP = Start-Process -FilePath $exePrompts -ArgumentList "-Action $Action" -PassThru -WindowStyle Hidden
        $done = $procP.WaitForExit(10000)
        if (-not $done) { try { $procP.Kill() } catch {} ; return [pscustomobject]@{ Code = -999; Log = 'TIMEOUT' } }
        $logTxt = if (Test-Path -LiteralPath $errLogFile) { (Get-Content -LiteralPath $errLogFile -Raw -Encoding UTF8).Trim() } else { '' }
        return [pscustomobject]@{ Code = $procP.ExitCode; Log = $logTxt }
    }
    finally {
        Remove-Item Env:\PWX_ERROR_LOG -ErrorAction SilentlyContinue
    }
}

$r12 = Invoke-GuiPromptCase 'ReadHost'
Assert-Test 'T-INP-12' 'PS51 InProcess GUI Read-Host throws NotSupportedException to PWX_ERROR_LOG' ($resPrompts.Success -and ($r12.Code -eq 1) -and ($r12.Log -match 'NotSupportedException|desteklenmez|not supported')) "Exit=$($r12.Code) Log=$($r12.Log)"

$r13 = Invoke-GuiPromptCase 'Credential'
Assert-Test 'T-INP-13' 'PS51 InProcess GUI Get-Credential throws NotSupportedException to PWX_ERROR_LOG' ($resPrompts.Success -and ($r13.Code -eq 1) -and ($r13.Log -match 'NotSupportedException|desteklenmez|not supported')) "Exit=$($r13.Code) Log=$($r13.Log)"

$r14a = Invoke-GuiPromptCase 'Choice'
$r14b = Invoke-GuiPromptCase 'NestedPrompt'
Assert-Test 'T-INP-14' 'PS51 InProcess GUI PromptForChoice & EnterNestedPrompt throw NotSupportedException' (($r14a.Code -eq 1) -and ($r14a.Log -match 'NotSupportedException|desteklenmez') -and ($r14b.Code -eq 1) -and ($r14b.Log -match 'NotSupportedException|desteklenmez')) "ChoiceExit=$($r14a.Code) NestedExit=$($r14b.Code)"

$r15 = Invoke-GuiPromptCase 'Throw'
Assert-Test 'T-INP-15' 'PS51 InProcess GUI terminating throw logs to PWX_ERROR_LOG' (($r15.Code -eq 1) -and ($r15.Log -match 'inproc-boom')) "Exit=$($r15.Code) Log=$($r15.Log)"

$results | Format-Table -AutoSize
$failCount = @($results | Where-Object Result -eq 'FAIL').Count
if ($failCount -gt 0) { exit 1 }
exit 0
