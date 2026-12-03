<#
.SYNOPSIS  pwxe PowerShell modülü testleri (manifest, dışa aktarımlar, Invoke-Pwxe uçtan uca).
.DESCRIPTION
  M-001..M-004 : manifest geçerliliği, sürüm uyumu, dışa aktarılan komut/alias'lar
  M-005..M-006 : Invoke-Pwxe ile PS51 derleme + EXE çalıştırma
  M-007..M-008 : Invoke-Pwxe ile PS7 derleme (Runtime/Architecture eşlemesi) + EXE çalıştırma
  M-009        : Test-PwxeEnvironment çalışır
  -SkipPS7 ile .NET SDK gerektiren testler atlanır.
#>
[CmdletBinding()]
param([switch]$SkipPS7)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root     = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $root 'pwxe.psd1'
$sample   = Join-Path $PSScriptRoot 'samples\hello.ps1'
$outRoot  = Join-Path $root 'artifacts\test-results\module'
$rows     = New-Object System.Collections.Generic.List[object]

function Add-Row($id, $name, $ok, $detail = '') {
    $rows.Add([pscustomobject]@{ Test = $id; Name = $name; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }); Detail = $detail })
}
function Invoke-Check($id, $name, [scriptblock]$body) {
    try { $r = & $body; Add-Row $id $name ([bool]$r[0]) ([string]$r[1]) }
    catch { Add-Row $id $name $false $_.Exception.Message }
}

New-Item -ItemType Directory -Force -Path $outRoot | Out-Null

Invoke-Check 'M-001' 'Manifest geçerli (Test-ModuleManifest)' {
    $m = Test-ModuleManifest -Path $manifest -ErrorAction Stop
    @($true, "sürüm: $($m.Version)")
}

Invoke-Check 'M-002' 'Manifest sürümü CHANGELOG ile uyumlu' {
    $v = (Test-ModuleManifest -Path $manifest).Version.ToString()
    $log = Get-Content -LiteralPath (Join-Path $root 'CHANGELOG.md') -Raw -Encoding UTF8
    @(($log -match [regex]::Escape("## [$v]")), "manifest: $v")
}

Remove-Module pwxe -ErrorAction SilentlyContinue
Import-Module $manifest -Force

Invoke-Check 'M-003' 'Invoke-Pwxe ve Test-PwxeEnvironment dışa aktarılır' {
    $cmds = (Get-Command -Module pwxe -CommandType Function).Name
    @((($cmds -contains 'Invoke-Pwxe') -and ($cmds -contains 'Test-PwxeEnvironment')), ($cmds -join ', '))
}

Invoke-Check 'M-004' "'pwxe' ve 'New-PwxeExecutable' alias'ları" {
    $a = (Get-Command -Module pwxe -CommandType Alias).Name
    @((($a -contains 'pwxe') -and ($a -contains 'New-PwxeExecutable')), ($a -join ', '))
}

# ---- PS51 uçtan uca
$ps51Exe = Join-Path $outRoot 'ps51\hello.exe'
Invoke-Check 'M-005' 'Invoke-Pwxe -Target PS51 derler' {
    $res = Invoke-Pwxe -Source $sample -Output $ps51Exe -Target PS51 -Title 'pwxe test' -FileVersion '1.2.3.4' -Force
    @(($res.Success -and (Test-Path -LiteralPath $ps51Exe)), $res.OutputPath)
}
Invoke-Check 'M-006' 'PS51 EXE çalışır, argüman + çıkış kodu' {
    $o = (& $ps51Exe -Message 'modul-test' -Code 3 | Out-String)
    $code = $LASTEXITCODE
    $ver = (Get-Item -LiteralPath $ps51Exe).VersionInfo.FileVersion
    @((($o -match 'modul-test') -and ($code -eq 3) -and ($ver -eq '1.2.3.4')), "çıkış: $code; sürüm: $ver")
}

# ---- PS7 uçtan uca (Runtime -> RuntimeMode eşlemesini doğrular)
if (-not $SkipPS7) {
    $ps7Out = Join-Path $outRoot 'ps7\hello.exe'
    $ps7Exe = $null
    Invoke-Check 'M-007' 'Invoke-Pwxe -Target PS7 -Runtime/-Architecture derler' {
        $res = Invoke-Pwxe -Source $sample -Output $ps7Out -Target PS7 -Runtime SelfContained -Architecture win-x64 -Force
        $script:ps7Exe = $res.OutputPath
        @(($res.Success -and $res.OutputPath -and (Test-Path -LiteralPath $res.OutputPath)), $res.OutputPath)
    }
    Invoke-Check 'M-008' 'PS7 EXE çalışır (yerleşik modüller yüklenir)' {
        if (-not $script:ps7Exe) { return @($false, 'EXE yok') }
        $o = (& $script:ps7Exe -Message 'ps7-modul' -Code 4 2>&1 | Out-String)
        $code = $LASTEXITCODE
        @((($o -match 'ps7-modul') -and ($o -match 'ğüşıöçĞÜŞİÖÇ') -and ($code -eq 4)), "çıkış: $code")
    }
}

Invoke-Check 'M-009' 'Test-PwxeEnvironment çalışır' {
    $null = Test-PwxeEnvironment *>&1
    @($true, '')
}

# ---- M-010 UAC ExecutionLevel
$execLevelExe = Join-Path $outRoot 'ps51\exec_level.exe'
Invoke-Check 'M-010' 'Invoke-Pwxe -ExecutionLevel highestAvailable derler' {
    $res = Invoke-Pwxe -Source $sample -Output $execLevelExe -Target PS51 -ExecutionLevel highestAvailable -Force
    @(($res.Success -and (Test-Path -LiteralPath $execLevelExe)), $res.OutputPath)
}

# ---- M-011 Code Signing
$signedExe = Join-Path $outRoot 'ps51\signed.exe'
Invoke-Check 'M-011' 'Invoke-Pwxe Authenticode ile EXE imzalar' {
    $cert = $null
    try {
        $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=PwxeTestSign' -CertStoreLocation 'Cert:\CurrentUser\My'
        $res = Invoke-Pwxe -Source $sample -Output $signedExe -Target PS51 -CertificateThumbprint $cert.Thumbprint -Force
        $sig = Get-AuthenticodeSignature -FilePath $signedExe
        $hasSig = ($sig -and $sig.SignerCertificate -and ($sig.SignerCertificate.Thumbprint -eq $cert.Thumbprint))
        @(($res.Success -and $hasSig), "İmza: $($sig.Status); Sertifika: $($sig.SignerCertificate.Subject)")
    }
    finally {
        if ($cert) {
            Remove-Item (Join-Path 'Cert:\CurrentUser\My' $cert.Thumbprint) -Force -ErrorAction SilentlyContinue
        }
    }
}

# ---- M-012 Contract parity & defaults (F1)
Invoke-Check 'M-012' 'Invoke-Pwxe parametre sözleşmesi ve varsayılan Target=PS51' {
    $cmd = Get-Command Invoke-Pwxe
    $buildScriptPath = Join-Path $root 'scripts\PwX-Build.ps1'
    $buildCmd = Get-Command $buildScriptPath
    $hasParams = @('PsSdkVersion', 'Framework', 'LogPath', 'KeepTemp', 'TestHooks', 'Runtime', 'Title', 'CertificatePassword') |
        ForEach-Object { $cmd.Parameters.ContainsKey($_) }
    $allPresent = ($hasParams -notcontains $false)
    $hasAliases = ($cmd.Parameters['Runtime'].Aliases -contains 'RuntimeMode') -and ($cmd.Parameters['Title'].Aliases -contains 'ProductName')
    $certParamIsObject = ($cmd.Parameters['CertificatePassword'].ParameterType -eq [object]) -and ($buildCmd.Parameters['CertificatePassword'].ParameterType -eq [object])

    $astMod = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'pwxe.psm1'), [ref]$null, [ref]$null)
    $astBld = [System.Management.Automation.Language.Parser]::ParseFile($buildScriptPath, [ref]$null, [ref]$null)
    $fnParams = $astMod.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-Pwxe' }, $true)[0].Body.ParamBlock.Parameters
    $bldParams = $astBld.ParamBlock.Parameters
    $modTargetDef = ($fnParams | Where-Object { $_.Name.VariablePath.UserPath -eq 'Target' }).DefaultValue.Value
    $bldTargetDef = ($bldParams | Where-Object { $_.Name.VariablePath.UserPath -eq 'Target' }).DefaultValue.Value
    $modTsaDef = ($fnParams | Where-Object { $_.Name.VariablePath.UserPath -eq 'TimestampServer' }).DefaultValue.Value
    $bldTsaDef = ($bldParams | Where-Object { $_.Name.VariablePath.UserPath -eq 'TimestampServer' }).DefaultValue.Value

    $defExe = Join-Path $outRoot 'ps51\default_target.exe'
    $res = Invoke-Pwxe -Source $sample -Output $defExe -Force
    $defOk = $res.Success -and ($res.Target -eq 'PS51') -and ($res.Mode -eq 'Console') -and ($res.Signed -eq $false) -and ($res.Timestamped -eq $false) -and (Test-Path -LiteralPath $defExe)

    $ok = $allPresent -and $hasAliases -and $certParamIsObject -and
          ($modTargetDef -eq 'PS51') -and ($bldTargetDef -eq 'PS51') -and
          ($modTsaDef -eq 'https://timestamp.digicert.com') -and ($bldTsaDef -eq 'https://timestamp.digicert.com') -and $defOk
    @($ok, "TargetDef=$modTargetDef/$bldTargetDef TSA=$bldTsaDef DefBuild=$($res.Target)/$($res.Mode)")
}

# ---- M-013 ProductVersion fallback + LogPath + KeepTemp (F1)
Invoke-Check 'M-013' 'ProductVersion geri dönüşü, LogPath ve KeepTemp çalışır' {
    $verExe = Join-Path $outRoot 'ps51\ver_fallback.exe'
    $customLog = Join-Path $outRoot 'logs\custom-build.log'
    if (Test-Path -LiteralPath $customLog) { Remove-Item -LiteralPath $customLog -Force }
    $res = Invoke-Pwxe -Source $sample -Output $verExe -FileVersion '2.1.0.0' -LogPath $customLog -Force
    $vi = (Get-Item -LiteralPath $verExe).VersionInfo
    $ok = $res.Success -and ($vi.FileVersion -eq '2.1.0.0') -and ($vi.ProductVersion -eq '2.1.0.0') -and
          ($res.LogPath -eq $customLog) -and (Test-Path -LiteralPath $customLog)
    @($ok, "ProductVer=$($vi.ProductVersion) LogExists=$(Test-Path -LiteralPath $customLog)")
}

# ---- M-014 Pre-build diagnostic error codes (F2)
Invoke-Check 'M-014' 'Derleme öncesi uyumsuz parametre tanılama kodları (PWX1010..1013, PWX3007)' {
    $diagDir = Join-Path $outRoot 'diag'
    New-Item -ItemType Directory -Force -Path $diagDir | Out-Null
    $cases = @(
        @{ Code = 'PWX1010'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1010.exe'); Target = 'PS51'; BindToMachine = $true; Force = $true } },
        @{ Code = 'PWX1011'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1011a.exe'); Target = 'PS7'; InProcess = $true; Force = $true } },
        @{ Code = 'PWX1011'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1011b.exe'); Target = 'PS7'; HostMode = 'InProcess'; Force = $true } },
        @{ Code = 'PWX1012'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1012a.exe'); Target = 'PS51'; SingleFile = $true; Force = $true } },
        @{ Code = 'PWX1012'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1012b.exe'); Target = 'PS51'; EnableTrim = $true; Force = $true } },
        @{ Code = 'PWX1012'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1012c.exe'); Target = 'PS51'; EnableUpx = $true; Force = $true } },
        @{ Code = 'PWX1012'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1012d.exe'); Target = 'PS51'; Runtime = 'FrameworkDependent'; Force = $true } },
        @{ Code = 'PWX3007'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd3007.exe'); Target = 'PS7'; EnableTrim = $true; Runtime = 'FrameworkDependent'; Force = $true } },
        @{ Code = 'PWX1013'; Args = @{ Source = $sample; Output = (Join-Path $diagDir 'd1013.exe'); Target = 'PS7'; EnableUpx = $true; SingleFile = $true; Force = $true } }
    )
    $allOk = $true
    $details = New-Object System.Collections.Generic.List[string]
    foreach ($c in $cases) {
        $p = $c.Args
        $r = Invoke-Pwxe @p
        $exit = $LASTEXITCODE
        $hasCode = @($r.Diagnostics | Where-Object { $_.Code -eq $c.Code }).Count -gt 0
        $noExe = -not (Test-Path -LiteralPath $p.Output)
        if ($r.Success -or ($exit -ne 1) -or -not $hasCode -or -not $noExe) {
            $allOk = $false
            $details.Add("$($c.Code): FAIL(success=$($r.Success),exit=$exit,hasCode=$hasCode)")
        } else {
            $details.Add("$($c.Code):OK")
        }
    }
    @($allOk, ($details -join '; '))
}

# ---- M-015 PFX signing via SecureString & PSCredential without /p CLI leak (F5)
Invoke-Check 'M-015' 'PFX imzalama SecureString/PSCredential kabul eder ve /p sızdırmaz' {
    $cert = $null
    $pfxPath = Join-Path $outRoot 'ps51\test-sign.pfx'
    $thumb = $null
    try {
        $pw = 'PwX-Test-Sign-2026!'
        $secPw = ConvertTo-SecureString -String $pw -AsPlainText -Force
        $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=PwxePfxSignTest' -CertStoreLocation 'Cert:\CurrentUser\My'
        $thumb = $cert.Thumbprint
        Export-PfxCertificate -Cert $cert -FilePath $pfxPath -Password $secPw | Out-Null
        Remove-Item -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $thumb) -DeleteKey -Force -ErrorAction SilentlyContinue
        $cert = $null

        $pfxExe1 = Join-Path $outRoot 'ps51\pfx_secstr.exe'
        $log1 = Join-Path $outRoot 'logs\pfx-secstr.log'
        $res1 = Invoke-Pwxe -Source $sample -Output $pfxExe1 -Target PS51 -CertificateFile $pfxPath -CertificatePassword $secPw -TimestampServer '' -LogPath $log1 -Force
        $sig1 = Get-AuthenticodeSignature -FilePath $pfxExe1
        $inStore1 = Test-Path -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $thumb)
        $log1Text = Get-Content -LiteralPath $log1 -Raw -Encoding UTF8

        $cred = New-Object System.Management.Automation.PSCredential('signer', $secPw)
        $pfxExe2 = Join-Path $outRoot 'ps51\pfx_cred.exe'
        $log2 = Join-Path $outRoot 'logs\pfx-cred.log'
        $res2 = Invoke-Pwxe -Source $sample -Output $pfxExe2 -Target PS51 -CertificateFile $pfxPath -CertificatePassword $cred -TimestampServer '' -LogPath $log2 -Force
        $sig2 = Get-AuthenticodeSignature -FilePath $pfxExe2
        $inStore2 = Test-Path -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $thumb)
        $log2Text = Get-Content -LiteralPath $log2 -Raw -Encoding UTF8

        $noLeak = ($log1Text -notmatch '(?i)\s/p\s') -and ($log1Text -notmatch [regex]::Escape($pw)) -and
                  ($log2Text -notmatch '(?i)\s/p\s') -and ($log2Text -notmatch [regex]::Escape($pw))
        $ok = $res1.Success -and $res1.Signed -and (-not $res1.Timestamped) -and ($sig1.SignerCertificate.Thumbprint -eq $thumb) -and (-not $inStore1) -and
              $res2.Success -and $res2.Signed -and (-not $res2.Timestamped) -and ($sig2.SignerCertificate.Thumbprint -eq $thumb) -and (-not $inStore2) -and
              $noLeak
        @($ok, "Sig1=$($sig1.Status) Sig2=$($sig2.Status) StoreClean=$(-not $inStore1 -and -not $inStore2) NoLeak=$noLeak")
    }
    finally {
        if ($thumb) {
            Remove-Item -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $thumb) -DeleteKey -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $pfxPath -Force -ErrorAction SilentlyContinue
    }
}

# ---- M-016 Pre-sign validation PWX5001 (missing private key, expired cert, wrong EKU, bad password type) (F5)
Invoke-Check 'M-016' 'İmzalama öncesi sertifika doğrulama PWX5001 döndürür' {
    $badCerts = New-Object System.Collections.Generic.List[string]
    $cerPath = Join-Path $outRoot 'ps51\nopriv.cer'
    $badSignDir = Join-Path $outRoot 'ps51\badsign'
    New-Item -ItemType Directory -Force -Path $badSignDir | Out-Null
    try {
        # 1) .cer (no private key)
        $c1 = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=PwxeNoPriv' -CertStoreLocation 'Cert:\CurrentUser\My'
        $badCerts.Add($c1.Thumbprint)
        Export-Certificate -Cert $c1 -FilePath $cerPath | Out-Null
        $rCer = Invoke-Pwxe -Source $sample -Output (Join-Path $badSignDir 'cer.exe') -Target PS51 -CertificateFile $cerPath -TimestampServer '' -Force

        # 2) Expired cert
        $c2 = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=PwxeExpired' -CertStoreLocation 'Cert:\CurrentUser\My' -NotBefore (Get-Date).AddDays(-10) -NotAfter (Get-Date).AddDays(-1)
        $badCerts.Add($c2.Thumbprint)
        $rExp = Invoke-Pwxe -Source $sample -Output (Join-Path $badSignDir 'exp.exe') -Target PS51 -CertificateThumbprint $c2.Thumbprint -TimestampServer '' -Force

        # 3) Non-CodeSigning EKU cert (default ClientAuth/ServerAuth without -Type CodeSigningCert)
        $c3 = New-SelfSignedCertificate -Subject 'CN=PwxeWrongEku' -CertStoreLocation 'Cert:\CurrentUser\My'
        $badCerts.Add($c3.Thumbprint)
        $rEku = Invoke-Pwxe -Source $sample -Output (Join-Path $badSignDir 'eku.exe') -Target PS51 -CertificateThumbprint $c3.Thumbprint -TimestampServer '' -Force

        # 4) Invalid CertificatePassword type
        $rType = Invoke-Pwxe -Source $sample -Output (Join-Path $badSignDir 'type.exe') -Target PS51 -CertificateThumbprint $c1.Thumbprint -CertificatePassword 12345 -TimestampServer '' -Force

        $ok = (-not $rCer.Success) -and (@($rCer.Diagnostics | Where-Object Code -eq 'PWX5001').Count -gt 0) -and
              (-not $rExp.Success) -and (@($rExp.Diagnostics | Where-Object Code -eq 'PWX5001').Count -gt 0) -and
              (-not $rEku.Success) -and (@($rEku.Diagnostics | Where-Object Code -eq 'PWX5001').Count -gt 0) -and
              (-not $rType.Success) -and (@($rType.Diagnostics | Where-Object Code -eq 'PWX5001').Count -gt 0)
        @($ok, "cer=$(-not $rCer.Success) exp=$(-not $rExp.Success) eku=$(-not $rEku.Success) type=$(-not $rType.Success)")
    }
    finally {
        foreach ($t in $badCerts) {
            Remove-Item -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $t) -DeleteKey -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $cerPath -Force -ErrorAction SilentlyContinue
    }
}

# ---- M-017 Missing or relative -Source reaches PWX1001 cleanly without raw exceptions
Invoke-Check 'M-017' 'Eksik -Source (göreli/mutlak/sürücü) PWX1001 döndürür ve geçerli göreli -Source varsayılan çıktı üretir' {
    $pathTestDir = Join-Path $outRoot 'path_source'
    New-Item -ItemType Directory -Force -Path $pathTestDir | Out-Null
    $relHello = Join-Path $pathTestDir 'rel_hello.ps1'
    Copy-Item -LiteralPath $sample -Destination $relHello -Force
    $relDefaultExe = Join-Path $pathTestDir 'rel_hello.exe'
    Remove-Item -LiteralPath $relDefaultExe -Force -ErrorAction SilentlyContinue

    $oldEap = $ErrorActionPreference
    Push-Location -LiteralPath $pathTestDir
    try {
        $cases = @(
            @{ Name = 'rel_no_out_stop'; Eap = 'Stop'; Args = @{ Source = '.\missing_rel.ps1' } },
            @{ Name = 'rel_no_out_cont'; Eap = 'Continue'; Args = @{ Source = '.\missing_rel.ps1' } },
            @{ Name = 'rel_sub_with_out'; Eap = 'Stop'; Args = @{ Source = 'sub\missing_sub.ps1'; Output = '.\out\should_not_exist.exe' } },
            @{ Name = 'abs_no_out'; Eap = 'Stop'; Args = @{ Source = (Join-Path $pathTestDir 'missing_abs.ps1') } },
            @{ Name = 'bad_drive_no_out'; Eap = 'Stop'; Args = @{ Source = 'Z:\__pwx_missing_drive__\missing.ps1' } }
        )
        $allOk = $true
        $details = New-Object System.Collections.Generic.List[string]
        foreach ($c in $cases) {
            $ErrorActionPreference = $c.Eap
            $p = $c.Args
            $r = Invoke-Pwxe @p
            $exit = $LASTEXITCODE
            $has1001 = @($r.Diagnostics | Where-Object { $_.Code -eq 'PWX1001' }).Count -gt 0
            if ($r.Success -or ($exit -ne 1) -or -not $has1001) {
                $allOk = $false
                $details.Add("$($c.Name):FAIL(success=$($r.Success),exit=$exit,has1001=$has1001)")
            } else {
                $details.Add("$($c.Name):PWX1001")
            }
        }

        $ErrorActionPreference = 'Stop'
        $rRelOk = Invoke-Pwxe -Source '.\rel_hello.ps1' -Force
        $relOutOk = $rRelOk.Success -and ($rRelOk.OutputPath -eq $relDefaultExe) -and (Test-Path -LiteralPath $relDefaultExe)
        if (-not $relOutOk) {
            $allOk = $false
            $details.Add("rel_valid:FAIL(out=$($rRelOk.OutputPath))")
        } else {
            $details.Add('rel_valid:OK')
        }
        @($allOk, ($details -join '; '))
    }
    finally {
        $ErrorActionPreference = $oldEap
        Pop-Location
    }
}

# ---- M-018 Missing or relative -Icon reaches PWX1008 cleanly (never silently dropped)
Invoke-Check 'M-018' 'Eksik -Icon (göreli/mutlak/sürücü) sessizce düşmez PWX1008 döndürür; geçerli göreli -Icon derler' {
    $iconTestDir = Join-Path $outRoot 'path_icon'
    New-Item -ItemType Directory -Force -Path $iconTestDir | Out-Null
    $validIco = Join-Path $iconTestDir 'valid_rel.ico'
    # Minimal valid 1x1 32bpp ICO (70 bytes)
    [byte[]]$icoBytes = @(
        0x00,0x00,0x01,0x00,0x01,0x00,
        0x01,0x01,0x00,0x00,0x01,0x00,0x20,0x00,0x30,0x00,0x00,0x00,0x16,0x00,0x00,0x00,
        0x28,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x02,0x00,0x00,0x00,0x01,0x00,0x20,0x00,
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0xFF,0xFF,0xFF,0xFF,0x00,0x00,0x00,0x00
    )
    [IO.File]::WriteAllBytes($validIco, $icoBytes)

    $oldEap = $ErrorActionPreference
    Push-Location -LiteralPath $iconTestDir
    try {
        $cases = @(
            @{ Name = 'rel_stop'; Eap = 'Stop'; Icon = '.\missing_rel.ico'; Out = (Join-Path $iconTestDir 'fail_rel_stop.exe') },
            @{ Name = 'rel_cont'; Eap = 'Continue'; Icon = '.\missing_rel.ico'; Out = (Join-Path $iconTestDir 'fail_rel_cont.exe') },
            @{ Name = 'rel_sub'; Eap = 'Continue'; Icon = 'sub\missing_sub.ico'; Out = (Join-Path $iconTestDir 'fail_rel_sub.exe') },
            @{ Name = 'abs_cont'; Eap = 'Continue'; Icon = (Join-Path $iconTestDir 'missing_abs.ico'); Out = (Join-Path $iconTestDir 'fail_abs.exe') },
            @{ Name = 'bad_drive'; Eap = 'Continue'; Icon = 'Z:\__pwx_missing_drive__\missing.ico'; Out = (Join-Path $iconTestDir 'fail_drive.exe') }
        )
        $allOk = $true
        $details = New-Object System.Collections.Generic.List[string]
        foreach ($c in $cases) {
            Remove-Item -LiteralPath $c.Out -Force -ErrorAction SilentlyContinue
            $ErrorActionPreference = $c.Eap
            $r = Invoke-Pwxe -Source $sample -Output $c.Out -Icon $c.Icon -Target PS51 -Force
            $exit = $LASTEXITCODE
            $has1008 = @($r.Diagnostics | Where-Object { $_.Code -eq 'PWX1008' }).Count -gt 0
            $noExe = -not (Test-Path -LiteralPath $c.Out)
            if ($r.Success -or ($exit -ne 1) -or -not $has1008 -or -not $noExe) {
                $allOk = $false
                $details.Add("$($c.Name):FAIL(success=$($r.Success),exit=$exit,has1008=$has1008,noExe=$noExe)")
            } else {
                $details.Add("$($c.Name):PWX1008")
            }
        }

        $ErrorActionPreference = 'Stop'
        $validIconExe = Join-Path $iconTestDir 'with_rel_icon.exe'
        $rIcoOk = Invoke-Pwxe -Source $sample -Output $validIconExe -Icon '.\valid_rel.ico' -Target PS51 -Force
        if (-not $rIcoOk.Success -or -not (Test-Path -LiteralPath $validIconExe)) {
            $allOk = $false
            $details.Add('rel_valid_ico:FAIL')
        } else {
            $details.Add('rel_valid_ico:OK')
        }
        @($allOk, ($details -join '; '))
    }
    finally {
        $ErrorActionPreference = $oldEap
        Pop-Location
    }
}

# ---- M-019 Missing -CertificateFile (relative/absolute/drive) reaches PWX5001 cleanly
Invoke-Check 'M-019' 'Eksik -CertificateFile (göreli/mutlak/sürücü) PWX5001 döndürür' {
    $certTestDir = Join-Path $outRoot 'path_cert'
    New-Item -ItemType Directory -Force -Path $certTestDir | Out-Null
    Push-Location -LiteralPath $certTestDir
    try {
        $cases = @(
            @{ Name = 'rel'; Cert = '.\missing_rel.pfx'; Out = (Join-Path $certTestDir 'cert_rel.exe') },
            @{ Name = 'abs'; Cert = (Join-Path $certTestDir 'missing_abs.pfx'); Out = (Join-Path $certTestDir 'cert_abs.exe') },
            @{ Name = 'drive'; Cert = 'Z:\__pwx_missing_drive__\missing.pfx'; Out = (Join-Path $certTestDir 'cert_drv.exe') }
        )
        $allOk = $true
        $details = New-Object System.Collections.Generic.List[string]
        foreach ($c in $cases) {
            $r = Invoke-Pwxe -Source $sample -Output $c.Out -CertificateFile $c.Cert -Target PS51 -Force
            $exit = $LASTEXITCODE
            $has5001 = @($r.Diagnostics | Where-Object { $_.Code -eq 'PWX5001' }).Count -gt 0
            if ($r.Success -or ($exit -ne 1) -or -not $has5001) {
                $allOk = $false
                $details.Add("$($c.Name):FAIL(success=$($r.Success),exit=$exit,codes=$(($r.Diagnostics.Code -join ',')))")
            } else {
                $details.Add("$($c.Name):PWX5001")
            }
        }
        @($allOk, ($details -join '; '))
    }
    finally {
        Pop-Location
    }
}

# ---- M-020 Pipeline $Source input + relative -Output / -LogPath resolution against caller CWD
Invoke-Check 'M-020' 'Pipeline $Source ve göreli -Output/-LogPath çağıran konumuna göre çözümlenir' {
    $pipeDir = Join-Path $outRoot 'path_pipe'
    New-Item -ItemType Directory -Force -Path $pipeDir | Out-Null
    $pipeOkSrc = Join-Path $pipeDir 'pipe_ok.ps1'
    Copy-Item -LiteralPath $sample -Destination $pipeOkSrc -Force
    $pipeOkExe = Join-Path $pipeDir 'pipe_ok.exe'
    Remove-Item -LiteralPath $pipeOkExe -Force -ErrorAction SilentlyContinue

    Push-Location -LiteralPath $pipeDir
    try {
        $pipeResults = @('.\missing_pipe.ps1', '.\pipe_ok.ps1' | Invoke-Pwxe -Target PS51 -Force)
        $p1Ok = (-not $pipeResults[0].Success) -and (@($pipeResults[0].Diagnostics | Where-Object Code -eq 'PWX1001').Count -gt 0)
        $p2Ok = $pipeResults[1].Success -and ($pipeResults[1].OutputPath -eq $pipeOkExe) -and (Test-Path -LiteralPath $pipeOkExe)

        $relOutExpected = Join-Path $pipeDir 'rel_sub\custom_rel.exe'
        $relLogExpected = Join-Path $pipeDir 'rel_build.log'
        Remove-Item -LiteralPath $relOutExpected, $relLogExpected -Force -ErrorAction SilentlyContinue
        $rRel = Invoke-Pwxe -Source $sample -Output '.\rel_sub\custom_rel.exe' -LogPath 'rel_build.log' -Target PS51 -Force
        $relOk = $rRel.Success -and ($rRel.OutputPath -eq $relOutExpected) -and (Test-Path -LiteralPath $relOutExpected) -and
                 ($rRel.LogPath -eq $relLogExpected) -and (Test-Path -LiteralPath $relLogExpected)

        $ok = $p1Ok -and $p2Ok -and $relOk
        @($ok, "PipeMissing=$p1Ok PipeOk=$p2Ok RelOutLog=$relOk")
    }
    finally {
        Pop-Location
    }
}

# ---- M-021 Direct PwX-Build.ps1 relative/missing -Source, -Icon, -Output, -LogPath handling
Invoke-Check 'M-021' 'PwX-Build.ps1 doğrudan çağrıda eksik/göreli -Source/-Icon/-Output/-LogPath yollarını doğru işler' {
    $directDir = Join-Path $outRoot 'path_direct'
    New-Item -ItemType Directory -Force -Path $directDir | Out-Null
    $buildScriptPath = Join-Path $root 'scripts\PwX-Build.ps1'
    $directSrc = Join-Path $directDir 'direct_hello.ps1'
    Copy-Item -LiteralPath $sample -Destination $directSrc -Force
    $directValidIco = Join-Path $directDir 'direct_valid.ico'
    [byte[]]$icoBytes = @(
        0x00,0x00,0x01,0x00,0x01,0x00,
        0x01,0x01,0x00,0x00,0x01,0x00,0x20,0x00,0x30,0x00,0x00,0x00,0x16,0x00,0x00,0x00,
        0x28,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x02,0x00,0x00,0x00,0x01,0x00,0x20,0x00,
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,
        0xFF,0xFF,0xFF,0xFF,0x00,0x00,0x00,0x00
    )
    [IO.File]::WriteAllBytes($directValidIco, $icoBytes)

    $oldEap = $ErrorActionPreference
    Push-Location -LiteralPath $directDir
    try {
        $ErrorActionPreference = 'Continue'
        $rSrc = & $buildScriptPath -Source '.\missing_direct.ps1'
        $eSrc = $LASTEXITCODE
        $okSrc = (-not $rSrc.Success) -and ($eSrc -eq 1) -and (@($rSrc.Diagnostics | Where-Object Code -eq 'PWX1001').Count -gt 0)

        $rIco = & $buildScriptPath -Source '.\direct_hello.ps1' -Output '.\direct_fail.exe' -Icon '.\missing_direct.ico' -Target PS51 -Force
        $eIco = $LASTEXITCODE
        $okIco = (-not $rIco.Success) -and ($eIco -eq 1) -and (@($rIco.Diagnostics | Where-Object Code -eq 'PWX1008').Count -gt 0)

        $ErrorActionPreference = 'Stop'
        $expectedExe = Join-Path $directDir 'sub_out\direct_ok.exe'
        $expectedLog = Join-Path $directDir 'direct_ok.log'
        Remove-Item -LiteralPath $expectedExe, $expectedLog -Force -ErrorAction SilentlyContinue
        $rOk = & $buildScriptPath -Source '.\direct_hello.ps1' -Output '.\sub_out\direct_ok.exe' -Icon '.\direct_valid.ico' -LogPath 'direct_ok.log' -Target PS51 -Force
        $okBuild = $rOk.Success -and ($rOk.OutputPath -eq $expectedExe) -and (Test-Path -LiteralPath $expectedExe) -and
                   ($rOk.LogPath -eq $expectedLog) -and (Test-Path -LiteralPath $expectedLog)

        @($okSrc -and $okIco -and $okBuild, "Src1001=$okSrc Ico1008=$okIco DirectOk=$okBuild")
    }
    finally {
        $ErrorActionPreference = $oldEap
        Pop-Location
    }
}

# ---- M-022 Invalid -Output fails pre-build with PWX1005 (no PWX9000, no compilation)
Invoke-Check 'M-022' 'Geçersiz -Output (karakter/dizin/sürücü/boşluk/son ek) derleme öncesi PWX1005 ile reddedilir' {
    $badOutDir = Join-Path $outRoot 'path_invalid_output'
    New-Item -ItemType Directory -Force -Path $badOutDir | Out-Null
    $existingSubDir = Join-Path $badOutDir 'existing_dir'
    New-Item -ItemType Directory -Force -Path $existingSubDir | Out-Null
    $drvRoot = Join-Path $badOutDir 'psdrive_root'
    New-Item -ItemType Directory -Force -Path $drvRoot | Out-Null
    $drvName = 'PwxTestOut'
    Remove-PSDrive -Name $drvName -Force -ErrorAction SilentlyContinue
    New-PSDrive -Name $drvName -PSProvider FileSystem -Root $drvRoot -Scope Global | Out-Null

    $buildScriptPath = Join-Path $root 'scripts\PwX-Build.ps1'
    $srcCopy = Join-Path $badOutDir 'src_copy.ps1'
    Copy-Item -LiteralPath $sample -Destination $srcCopy -Force
    $defaultCopyExe = Join-Path $badOutDir 'src_copy.exe'
    $relOkExe = Join-Path $outRoot 'rel_ok.exe'
    $multiDotExe = Join-Path $badOutDir 'multi.dot.exe'
    $drvExe = Join-Path $drvRoot 'ok.exe'
    $bracketExe = Join-Path $badOutDir '[valid_dir]\ok[1].exe'
    Remove-Item -LiteralPath $defaultCopyExe, $relOkExe, $multiDotExe, $drvExe, $bracketExe -Force -ErrorAction SilentlyContinue

    $targetsToTest = if ($SkipPS7) { @('PS51') } else { @('PS51', 'PS7') }
    $invalidOutputs = @(
        @{ Name = 'pipe';              Val = 'bad|out.exe' },
        @{ Name = 'baddir';            Val = 'sub\bad<dir>\out.exe' },
        @{ Name = 'wildcard';          Val = 'bad*out.exe' },
        @{ Name = 'drive_pipe';        Val = 'C:bad|out.exe' },
        @{ Name = 'bad_drive';         Val = 'a:b.exe' },
        @{ Name = 'ads_colon';         Val = 'bad:stream.exe' },
        @{ Name = 'nonfs';             Val = 'Env:\out.exe' },
        @{ Name = 'dir_slash';         Val = '.\onlydir\' },
        @{ Name = 'reserved';          Val = 'CON.exe' },
        @{ Name = 'empty';             Val = '' },
        @{ Name = 'whitespace';        Val = '   ' },
        @{ Name = 'dot';               Val = '.' },
        @{ Name = 'dotdot';            Val = '..' },
        @{ Name = 'sub_dot';           Val = 'sub\.' },
        @{ Name = 'sub_dotdot';        Val = 'sub\..' },
        @{ Name = 'drive_only';        Val = 'C:' },
        @{ Name = 'nonfs_colon';       Val = 'Env:' },
        @{ Name = 'existing_dir_rel';  Val = '.\existing_dir' },
        @{ Name = 'existing_dir_abs';  Val = $existingSubDir },
        @{ Name = 'trailing_space';    Val = 'trailing .exe' },
        @{ Name = 'trailing_dot';      Val = 'trailing..exe' }
    )

    $allOk = $true
    $details = New-Object System.Collections.Generic.List[string]
    Push-Location -LiteralPath $badOutDir
    try {
        $idx = 0
        foreach ($tgt in $targetsToTest) {
            foreach ($case in $invalidOutputs) {
                $idx++
                $logMod = Join-Path $badOutDir ("mod_${tgt}_$idx.log")
                Remove-Item -LiteralPath $logMod -Force -ErrorAction SilentlyContinue
                $rMod = Invoke-Pwxe -Source '.\src_copy.ps1' -Output $case.Val -Target $tgt -LogPath $logMod -Force
                $eMod = $LASTEXITCODE
                $has1005 = @($rMod.Diagnostics | Where-Object { $_.Code -eq 'PWX1005' }).Count -gt 0
                $has1006 = @($rMod.Diagnostics | Where-Object { $_.Code -eq 'PWX1006' }).Count -gt 0
                $has9000 = @($rMod.Diagnostics | Where-Object { $_.Code -eq 'PWX9000' }).Count -gt 0
                $logTxt = if (Test-Path -LiteralPath $logMod) { Get-Content -LiteralPath $logMod -Raw -Encoding UTF8 } else { '' }
                $compiled = ($logTxt -match 'csc\.exe compiling|dotnet publish running')
                if ($rMod.Success -or ($eMod -ne 1) -or ($null -ne $rMod.OutputPath) -or -not $has1005 -or $has1006 -or $has9000 -or $compiled) {
                    $allOk = $false
                    $details.Add("mod/$tgt/$($case.Name):FAIL(succ=$($rMod.Success),exit=$eMod,1005=$has1005,1006=$has1006,9000=$has9000,comp=$compiled)")
                }

                $logDir = Join-Path $badOutDir ("dir_${tgt}_$idx.log")
                Remove-Item -LiteralPath $logDir -Force -ErrorAction SilentlyContinue
                $rDir = & $buildScriptPath -Source '.\src_copy.ps1' -Output $case.Val -Target $tgt -LogPath $logDir -Force
                $eDir = $LASTEXITCODE
                $d1005 = @($rDir.Diagnostics | Where-Object { $_.Code -eq 'PWX1005' }).Count -gt 0
                $d1006 = @($rDir.Diagnostics | Where-Object { $_.Code -eq 'PWX1006' }).Count -gt 0
                $d9000 = @($rDir.Diagnostics | Where-Object { $_.Code -eq 'PWX9000' }).Count -gt 0
                $dLogTxt = if (Test-Path -LiteralPath $logDir) { Get-Content -LiteralPath $logDir -Raw -Encoding UTF8 } else { '' }
                $dCompiled = ($dLogTxt -match 'csc\.exe compiling|dotnet publish running')
                if ($rDir.Success -or ($eDir -ne 1) -or ($null -ne $rDir.OutputPath) -or -not $d1005 -or $d1006 -or $d9000 -or $dCompiled) {
                    $allOk = $false
                    $details.Add("dir/$tgt/$($case.Name):FAIL(succ=$($rDir.Success),exit=$eDir,1005=$d1005,1006=$d1006,9000=$d9000,comp=$dCompiled)")
                }
            }
        }

        $leakCandidates = @(
            $defaultCopyExe,
            (Join-Path $badOutDir 'existing_dir.exe'),
            (Join-Path $badOutDir 'sub.exe'),
            (Join-Path $badOutDir 'sub'),
            (Join-Path $outRoot 'path_invalid_output.exe'),
            (Join-Path (Split-Path -Parent $outRoot) 'module.exe')
        )
        foreach ($lk in $leakCandidates) {
            if (Test-Path -LiteralPath $lk) {
                $allOk = $false
                $details.Add("leaked:$lk")
            }
        }
        $trailingLeaks = @([IO.Directory]::GetFileSystemEntries($badOutDir) | Where-Object { [IO.Path]::GetFileName($_) -match '^trailing' })
        if ($trailingLeaks.Count -gt 0) {
            $allOk = $false
            $details.Add("trailing_leak:$($trailingLeaks -join ',')")
        }

        # Valid relative parent, FileSystem PSDrive, bracket path, and multi-dot filename must still succeed
        $rRel = Invoke-Pwxe -Source '.\src_copy.ps1' -Output '..\rel_ok.exe' -Target PS51 -Force
        $relOk = $rRel.Success -and (Test-Path -LiteralPath $relOkExe)
        if (-not $relOk) { $allOk = $false; $details.Add('rel_ok:FAIL') }

        $rDrv = Invoke-Pwxe -Source '.\src_copy.ps1' -Output "${drvName}:\ok.exe" -Target PS51 -Force
        $drvOk = $rDrv.Success -and (Test-Path -LiteralPath $drvExe)
        if (-not $drvOk) { $allOk = $false; $details.Add('psdrive_ok:FAIL') }

        $rBracket = Invoke-Pwxe -Source '.\src_copy.ps1' -Output '.\[valid_dir]\ok[1].exe' -Target PS51 -Force
        $bracketOk = $rBracket.Success -and (Test-Path -LiteralPath $bracketExe)
        if (-not $bracketOk) { $allOk = $false; $details.Add('bracket_valid:FAIL') }

        $rMultiDot = Invoke-Pwxe -Source '.\src_copy.ps1' -Output '.\multi.dot.exe' -Target PS51 -Force
        $multiDotOk = $rMultiDot.Success -and (Test-Path -LiteralPath $multiDotExe)
        if (-not $multiDotOk) { $allOk = $false; $details.Add('multi_dot:FAIL') }

        if ($allOk) {
            $details.Add("Targets=$($targetsToTest -join ','); Cases=$($invalidOutputs.Count)x2; Pos=Rel,Drv,Bracket,MultiDot")
        }
        @($allOk, ($details -join '; '))
    }
    finally {
        Pop-Location
        Remove-PSDrive -Name $drvName -Force -ErrorAction SilentlyContinue
    }
}

Remove-Module pwxe -ErrorAction SilentlyContinue

($rows | Format-Table -AutoSize | Out-String -Width 200).TrimEnd() | Write-Host
if ($rows | Where-Object Result -eq 'FAIL') { exit 1 }
$global:LASTEXITCODE = 0
exit 0
                                          