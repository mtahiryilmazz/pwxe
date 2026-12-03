#Requires -Version 5.1
<#
.SYNOPSIS
  Shared helper functions for pwxe (PwX Build Engine).
#>

if (-not (Get-Variable -Name 'Diags' -Scope Script -ErrorAction SilentlyContinue) -or $null -eq $script:Diags) {
    $script:Diags = New-Object System.Collections.Generic.List[object]
}
if (-not (Get-Variable -Name 'LogFile' -Scope Script -ErrorAction SilentlyContinue)) {
    $script:LogFile = $null
}
if (-not (Get-Variable -Name 'SrcPath' -Scope Script -ErrorAction SilentlyContinue)) {
    $script:SrcPath = $null
}
if (-not (Get-Variable -Name 'Utf8NoBom' -Scope Script -ErrorAction SilentlyContinue) -or $null -eq $script:Utf8NoBom) {
    $script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
}
if (-not (Get-Variable -Name 'Utf8Bom' -Scope Script -ErrorAction SilentlyContinue) -or $null -eq $script:Utf8Bom) {
    $script:Utf8Bom = New-Object System.Text.UTF8Encoding($true)
}

function Write-Log {
    param(
        [string]$Msg,
        [ValidateSet('Info', 'Warning', 'Error', 'Debug')][string]$Level = 'Info'
    )
    $line = '[{0:HH:mm:ss}] [{1}] {2}' -f (Get-Date), $Level.ToUpperInvariant(), $Msg
    if ($script:LogFile) {
        [IO.File]::AppendAllText($script:LogFile, $line + [Environment]::NewLine, $script:Utf8NoBom)
    }
    switch ($Level) {
        'Info'    { Write-Host $line }
        'Warning' { Write-Host $line -ForegroundColor Yellow }
        'Error'   { Write-Host $line -ForegroundColor Red }
        'Debug'   { }
    }
}

function Add-Diag {
    param(
        [string]$Severity,
        [string]$Code,
        [string]$Message,
        [int]$Line = 0,
        [int]$Column = 0
    )
    $script:Diags.Add([pscustomobject]@{
        Severity   = $Severity
        Code       = $Code
        Message    = $Message
        SourcePath = $script:SrcPath
        Line       = $Line
        Column     = $Column
    })
    $loc = if ($Line -gt 0) { " (line $Line, col $Column)" } else { '' }
    Write-Log "$Code $Message$loc" $Severity
}

function Stop-Build {
    param(
        [string]$Code,
        [string]$Message,
        [int]$Line = 0,
        [int]$Column = 0
    )
    Add-Diag 'Error' $Code $Message $Line $Column
    throw 'PWX_BUILD_FAILED'
}

function Invoke-Native {
    param(
        [string]$File,
        [string[]]$Arguments,
        [string]$WorkDir
    )
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $WorkDir
    try {
        & $File @Arguments 2>&1 | ForEach-Object { Write-Log ([string]$_) 'Debug' }
        $code = $LASTEXITCODE
    }
    finally {
        Pop-Location
        $ErrorActionPreference = $old
    }
    return $code
}

function Get-ScriptText {
    param([string]$Path)
    $bytes = [IO.File]::ReadAllBytes($Path)
    $start = 0
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $start = 3 }
    try {
        $strict = New-Object System.Text.UTF8Encoding($false, $true)
        return $strict.GetString($bytes, $start, $bytes.Length - $start)
    }
    catch {
        Add-Diag 'Warning' 'PWX2001' 'Source is not valid UTF-8; reading as fallback encoding. Saving source with UTF-8 BOM is recommended.'
        try { $enc = [Text.Encoding]::GetEncoding(1252) } catch { $enc = [Text.Encoding]::Default }
        return $enc.GetString($bytes)
    }
}

function ConvertTo-CsLiteral {
    param([string]$s)
    if ($null -eq $s) { $s = '' }
    ($s -replace '\\', '\\' -replace '"', '\"' -replace "[\r\n]+", ' ')
}

function ConvertTo-XmlText {
    param([string]$s)
    [Security.SecurityElement]::Escape($s)
}

function Get-PwxeTimestampPresets {
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    return [string[]]@(
        'https://timestamp.digicert.com',
        'https://timestamp.sectigo.com',
        'https://timestamp.globalsign.com/tsa/r6advanced1',
        'http://timestamp.digicert.com',
        'https://tsa.swisssign.net'
    )
}

function New-SelfSignedCodeCert {
    [CmdletBinding()]
    param(
        [string]$Subject = 'CN=PwX Self-Signed Code Signing',
        [string]$CertStoreLocation = 'Cert:\CurrentUser\My',
        [ValidateRange(1, 36500)][int]$ValidityDays = 365,
        [string]$FriendlyName = 'PwX Studio Code Signing',
        [Alias('ExportPfxPath')][string]$OutputPfxPath,
        [object]$Password,
        [switch]$TrustInCurrentUserRoot,
        [switch]$PassThru
    )

    if ([string]::IsNullOrWhiteSpace($Subject)) {
        throw 'Subject cannot be empty.'
    }
    if ([string]::IsNullOrWhiteSpace($CertStoreLocation) -or -not (Test-Path -LiteralPath $CertStoreLocation)) {
        throw "Certificate store location not found: $CertStoreLocation"
    }

    $secPass = $null
    if ($OutputPfxPath) {
        if ([string]::IsNullOrWhiteSpace($OutputPfxPath)) {
            throw 'OutputPfxPath cannot be empty or whitespace.'
        }
        if ($null -eq $Password) {
            throw 'Password is required when OutputPfxPath is specified.'
        }
        if ($Password -is [System.Security.SecureString]) {
            if ($Password.Length -eq 0) { throw 'Password SecureString cannot be empty.' }
            $secPass = $Password
        }
        elseif ($Password -is [System.Management.Automation.PSCredential]) {
            if ($null -eq $Password.Password -or $Password.Password.Length -eq 0) { throw 'Credential password cannot be empty.' }
            $secPass = $Password.Password
        }
        elseif ($Password -is [string]) {
            if ([string]::IsNullOrEmpty($Password)) { throw 'Password string cannot be empty.' }
            $secPass = ConvertTo-SecureString -String $Password -AsPlainText -Force
        }
        else {
            throw "Unsupported Password type '$($Password.GetType().FullName)'. Expected SecureString, PSCredential, or String."
        }
    }

    $cn = if ($Subject -match '(^|,\s*)CN=') { $Subject } else { "CN=$Subject" }
    $now = Get-Date
    $certParams = @{
        Type              = 'CodeSigningCert'
        Subject           = $cn
        CertStoreLocation = $CertStoreLocation
        NotBefore         = $now.AddMinutes(-5)
        NotAfter          = $now.AddDays($ValidityDays)
        KeyExportPolicy   = 'Exportable'
    }
    if (-not [string]::IsNullOrWhiteSpace($FriendlyName)) {
        $certParams.FriendlyName = $FriendlyName
    }

    $cert = New-SelfSignedCertificate @certParams

    $resolvedPfxPath = $null
    if ($OutputPfxPath) {
        $resolvedPfxPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPfxPath)
        $parent = Split-Path -Parent $resolvedPfxPath
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Export-PfxCertificate -Cert $cert -FilePath $resolvedPfxPath -Password $secPass | Out-Null
    }

    if ($TrustInCurrentUserRoot) {
        $pubCert = $null
        $rootStore = $null
        try {
            $pubBytes = $cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert)
            $pubCert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 (,$pubBytes)
            $rootStore = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'CurrentUser')
            $rootStore.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
            $exists = $false
            foreach ($existing in $rootStore.Certificates) {
                if ($existing.Thumbprint -eq $cert.Thumbprint) { $exists = $true; break }
            }
            if (-not $exists) {
                $rootStore.Add($pubCert)
            }
        }
        finally {
            if ($rootStore) { $rootStore.Close() }
            if ($pubCert) { $pubCert.Dispose() }
        }
    }

    $null = $PassThru
    [pscustomobject]@{
        Thumbprint  = $cert.Thumbprint
        Subject     = $cert.Subject
        NotBefore   = $cert.NotBefore
        NotAfter    = $cert.NotAfter
        StorePath   = (Join-Path $CertStoreLocation $cert.Thumbprint)
        PfxPath     = $resolvedPfxPath
        Certificate = $cert
    }
}

function New-AppManifest {
    param(
        [string]$Path,
        [string]$ExecutionLevel = 'asInvoker',
        [bool]$DpiAware = $false,
        [bool]$OsSupport = $false,
        [bool]$LongPathAware = $false
    )
    $windows = if ($DpiAware -or $LongPathAware) {
        $dpiNode = if ($DpiAware) { '<dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware><dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2</dpiAwareness>' } else { '' }
        $longNode = if ($LongPathAware) { '<longPathAware xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">true</longPathAware>' } else { '' }
        '<application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings>' + $dpiNode + $longNode + '</windowsSettings></application>'
    } else { '' }
    $compat = if ($OsSupport) { '<compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/><supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}"/></application></compatibility>' } else { '' }
    $xml = '<?xml version="1.0" encoding="utf-8" standalone="yes"?><assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0"><assemblyIdentity version="1.0.0.0" processorArchitecture="*" name="PwXApp" type="win32"/><trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="{0}" uiAccess="false" /></requestedPrivileges></security></trustInfo>{1}{2}</assembly>' -f $ExecutionLevel, $windows, $compat
    [IO.File]::WriteAllText($Path, $xml, $script:Utf8NoBom)
}

function New-AppConfig {
    param([string]$Path)
    $xml = '<?xml version="1.0" encoding="utf-8"?><configuration><startup useLegacyV2RuntimeActivationPolicy="true"><supportedRuntime version="v4.0" sku=".NETFramework,Version=v4.0"/></startup></configuration>'
    [IO.File]::WriteAllText($Path, $xml, $script:Utf8NoBom)
}

function Invoke-CodeSign {
    param(
        [string]$TargetExe,
        [string]$Thumbprint,
        [string]$CertFile,
        [object]$CertPassword,
        [string]$Timestamp
    )
    if (-not $Thumbprint -and -not $CertFile) {
        return [pscustomobject]@{ Signed = $false; Timestamped = $false }
    }

    Write-Log 'Signing executable...'
    $cert = $null
    $cleanThumb = $null
    $signThumb = $null
    $fromLocalMachine = $false
    $importedForSign = $false
    $secPass = $null

    if ($null -ne $CertPassword) {
        if ($CertPassword -is [System.Security.SecureString]) {
            if ($CertPassword.Length -gt 0) { $secPass = $CertPassword }
        }
        elseif ($CertPassword -is [System.Management.Automation.PSCredential]) {
            if ($CertPassword.Password -and $CertPassword.Password.Length -gt 0) { $secPass = $CertPassword.Password }
        }
        elseif ($CertPassword -is [string]) {
            if (-not [string]::IsNullOrEmpty($CertPassword)) {
                $secPass = ConvertTo-SecureString -String $CertPassword -AsPlainText -Force
            }
        }
        else {
            Stop-Build 'PWX5001' "Unsupported CertificatePassword type '$($CertPassword.GetType().FullName)'. Expected SecureString, PSCredential, or String."
        }
    }

    if ($Thumbprint) {
        $cleanThumb = ($Thumbprint -replace '\s+', '').ToUpperInvariant()
        $cert = Get-ChildItem -Path 'Cert:\CurrentUser\My', 'Cert:\LocalMachine\My' -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.Thumbprint -eq $cleanThumb } | Select-Object -First 1
        if (-not $cert) {
            Stop-Build 'PWX5001' "Code signing certificate with thumbprint '$Thumbprint' not found in Cert:\CurrentUser\My or Cert:\LocalMachine\My."
        }
        $fromLocalMachine = ($cert.PSParentPath -match 'LocalMachine')
        $signThumb = $cert.Thumbprint
    }
    elseif ($CertFile) {
        $resolvedCert = if (-not [string]::IsNullOrWhiteSpace($CertFile)) {
            Resolve-Path -LiteralPath $CertFile -ErrorAction SilentlyContinue
        } else { $null }
        $fullCertPath = if ($resolvedCert) { @($resolvedCert)[0].ProviderPath } else { $null }
        if (-not $fullCertPath -or -not (Test-Path -LiteralPath $fullCertPath -PathType Leaf -ErrorAction SilentlyContinue)) {
            Stop-Build 'PWX5001' "Code signing certificate file not found: $CertFile"
        }
        try {
            $flags = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::UserKeySet -bor
                     [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::PersistKeySet -bor
                     [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::Exportable
            if ($null -ne $secPass) {
                $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($fullCertPath, $secPass, $flags)
            }
            else {
                $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($fullCertPath, [string]::Empty, $flags)
            }
        }
        catch {
            Stop-Build 'PWX5001' "Failed to load certificate from $CertFile : $($_.Exception.Message)"
        }
        $signThumb = $cert.Thumbprint
    }

    $signed = $false
    $timestamped = $false
    try {
        if (-not $cert.HasPrivateKey) {
            Stop-Build 'PWX5001' "Certificate '$($cert.Subject)' ($($cert.Thumbprint)) does not contain a private key."
        }
        $now = Get-Date
        if ($now -lt $cert.NotBefore -or $now -gt $cert.NotAfter) {
            Stop-Build 'PWX5001' "Certificate '$($cert.Subject)' ($($cert.Thumbprint)) is outside its validity period ($($cert.NotBefore.ToString('u')) .. $($cert.NotAfter.ToString('u')))."
        }
        $ekuExts = @($cert.Extensions | Where-Object { $_ -is [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension] })
        if ($ekuExts.Count -gt 0) {
            $ekuOids = @($ekuExts | ForEach-Object { $_.EnhancedKeyUsages } | ForEach-Object { $_.Value })
            if ($ekuOids -notcontains '1.3.6.1.5.5.7.3.3') {
                Stop-Build 'PWX5001' "Certificate '$($cert.Subject)' ($($cert.Thumbprint)) does not have the Code Signing EKU (1.3.6.1.5.5.7.3.3)."
            }
        }
        else {
            Write-Log "Certificate '$($cert.Subject)' ($($cert.Thumbprint)) has no Enhanced Key Usage extensions; proceeding without EKU restriction." 'Warning'
        }

        if ($CertFile) {
            $existingStoreCert = Get-Item -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $signThumb) -ErrorAction SilentlyContinue
            if (-not $existingStoreCert) {
                $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('My', 'CurrentUser')
                $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
                try {
                    $store.Add($cert)
                    $importedForSign = $true
                }
                finally {
                    $store.Close()
                }
            }
        }

        $signtool = $null
        $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
        if ($cmd) { $signtool = $cmd.Source }
        else {
            $kitsBin = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
            if (Test-Path -LiteralPath $kitsBin) {
                $cands = @(Get-ChildItem -LiteralPath $kitsBin -Filter signtool.exe -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { $_.FullName -match '\\x64\\' } |
                    Sort-Object FullName -Descending)
                if ($cands.Count -gt 0) { $signtool = $cands[0].FullName }
            }
        }

        $effectiveTs = $Timestamp
        if ($signtool) {
            Write-Log "Using signtool: $signtool" 'Debug'
            $tsCandidates = @($Timestamp)
            if ($Timestamp -match '^https://(.+)$') {
                $tsCandidates += ('http://' + $Matches[1])
            }
            foreach ($tsUrl in $tsCandidates) {
                if ($tsUrl -ne $Timestamp) {
                    Write-Log "Windows signtool/Authenticode rejects HTTPS timestamp URLs ($Timestamp); retrying with HTTP TSA endpoint ($tsUrl)." 'Warning'
                    $effectiveTs = $tsUrl
                }
                $stArgs = New-Object System.Collections.Generic.List[string]
                $stArgs.Add('sign'); $stArgs.Add('/fd'); $stArgs.Add('SHA256')
                if ($tsUrl) {
                    $stArgs.Add('/tr'); $stArgs.Add($tsUrl); $stArgs.Add('/td'); $stArgs.Add('SHA256')
                }
                if ($fromLocalMachine) {
                    $stArgs.Add('/sm')
                }
                $stArgs.Add('/sha1'); $stArgs.Add($signThumb)
                $stArgs.Add($TargetExe)
                $code = Invoke-Native $signtool $stArgs.ToArray() (Split-Path -Parent $TargetExe)
                if ($code -eq 0) {
                    $signed = $true
                    $timestamped = [bool]$tsUrl
                    Write-Log 'Binary successfully signed with signtool.'
                    break
                }
            }
            if (-not $signed) {
                Write-Log "signtool failed (exit code $code), attempting fallback to Set-AuthenticodeSignature..." 'Warning'
            }
        }

        if (-not $signed) {
            try {
                if ($effectiveTs -match '^https://(.+)$') {
                    $httpTs = 'http://' + $Matches[1]
                    Write-Log "Set-AuthenticodeSignature does not support HTTPS timestamp URLs ($effectiveTs); using HTTP TSA endpoint ($httpTs)." 'Warning'
                    $effectiveTs = $httpTs
                }
                $signArgs = @{
                    FilePath      = $TargetExe
                    Certificate   = $cert
                    HashAlgorithm = 'SHA256'
                }
                if ($effectiveTs) { $signArgs.TimestampServer = $effectiveTs }
                $sigResult = Set-AuthenticodeSignature @signArgs
                if ($sigResult.Status -eq 'Valid' -or $sigResult.Status -eq 'UnknownError') {
                    $signed = $true
                    $timestamped = [bool]($effectiveTs -and $sigResult.TimeStamperCertificate)
                    Write-Log "Binary signed with Set-AuthenticodeSignature (Status: $($sigResult.Status))."
                }
                else {
                    Write-Log "Set-AuthenticodeSignature returned status: $($sigResult.Status) - $($sigResult.StatusMessage)" 'Warning'
                }
            }
            catch {
                Stop-Build 'PWX5001' "Code signing failed: $($_.Exception.Message)"
            }
        }
    }
    finally {
        if ($importedForSign -and $signThumb) {
            Remove-Item -LiteralPath (Join-Path 'Cert:\CurrentUser\My' $signThumb) -DeleteKey -Force -ErrorAction SilentlyContinue
        }
        if ($CertFile -and $cert -and ($cert -is [System.IDisposable])) {
            $cert.Dispose()
        }
    }

    return [pscustomobject]@{ Signed = $signed; Timestamped = $timestamped }
}

function Protect-PwXPayload {
    param(
        [byte[]]$PlainBytes,
        [switch]$BindMachine
    )

    $magic = [System.Text.Encoding]::ASCII.GetBytes("PWXENC01")
    $flag = if ($BindMachine) { [byte]1 } else { [byte]0 }

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.KeySize = 256
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $aes.GenerateKey()
    $aes.GenerateIV()

    $encryptor = $aes.CreateEncryptor()
    $cipherBytes = $encryptor.TransformFinalBlock($PlainBytes, 0, $PlainBytes.Length)

    $keyBytes = $aes.Key
    if ($BindMachine) {
        Add-Type -AssemblyName System.Security
        $entropy = [System.Text.Encoding]::UTF8.GetBytes("PwX-Machine-Binding-Entropy-v1.8.0")
        $keyBytes = [System.Security.Cryptography.ProtectedData]::Protect(
            $keyBytes,
            $entropy,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser
        )
    }

    $hmac = New-Object System.Security.Cryptography.HMACSHA256 (,$aes.Key)
    $msHmac = New-Object System.IO.MemoryStream
    $msHmac.WriteByte($flag)
    $msHmac.Write($aes.IV, 0, $aes.IV.Length)
    $msHmac.Write($keyBytes, 0, $keyBytes.Length)
    $msHmac.Write($cipherBytes, 0, $cipherBytes.Length)
    $tag = $hmac.ComputeHash($msHmac.ToArray())

    $outMs = New-Object System.IO.MemoryStream
    $outMs.Write($magic, 0, $magic.Length)
    $outMs.WriteByte($flag)
    $outMs.Write($aes.IV, 0, $aes.IV.Length)

    $keyLenBytes = [System.BitConverter]::GetBytes([uint16]$keyBytes.Length)
    $outMs.Write($keyLenBytes, 0, $keyLenBytes.Length)
    $outMs.Write($keyBytes, 0, $keyBytes.Length)

    $outMs.Write($tag, 0, $tag.Length)

    $cipherLenBytes = [System.BitConverter]::GetBytes([int]$cipherBytes.Length)
    $outMs.Write($cipherLenBytes, 0, $cipherLenBytes.Length)
    $outMs.Write($cipherBytes, 0, $cipherBytes.Length)

    return $outMs.ToArray()
}

function Resolve-ValidatedOutputPath {
    param(
        [string]$RawOutput,
        [bool]$OutputProvided,
        [string]$ResolvedSource,
        [System.Management.Automation.SessionState]$CallerSessionState
    )
    if ($OutputProvided -and [string]::IsNullOrWhiteSpace($RawOutput)) {
        Stop-Build 'PWX1005' 'Output path cannot be empty or whitespace.'
    }
    if ([string]::IsNullOrWhiteSpace($RawOutput)) {
        return [IO.Path]::ChangeExtension($ResolvedSource, '.exe')
    }

    $hasInvalidPathChars = {
        param([string]$Val)
        $badPathChars = [IO.Path]::GetInvalidPathChars()
        if ($Val.IndexOfAny($badPathChars) -ge 0) { return $true }
        if ($Val.IndexOfAny([char[]]@('"', '<', '>', '|', '*', '?')) -ge 0) { return $true }
        foreach ($ch in $Val.ToCharArray()) {
            if ([int]$ch -lt 32) { return $true }
        }
        return $false
    }

    if (& $hasInvalidPathChars $RawOutput) {
        Stop-Build 'PWX1005' "Output path contains invalid characters: $RawOutput"
    }
    if ($RawOutput -match '[\\/]$' -or $RawOutput -match '(^|[\\/])\.\.?$' -or $RawOutput -match '^[^\\/:]+:(\.\.?|[\\/])?$') {
        Stop-Build 'PWX1005' "Output path must specify a file name, not a directory or drive root: $RawOutput"
    }

    $outProvider = $null
    $outDrive = $null
    $resolved = $null
    try {
        $resolved = $CallerSessionState.Path.GetUnresolvedProviderPathFromPSPath($RawOutput, [ref]$outProvider, [ref]$outDrive)
    }
    catch {
        if ($RawOutput -match '^([^\\/:]+):[\\/](.+)$') {
            $drvObj = Get-PSDrive -Name $Matches[1] -ErrorAction SilentlyContinue
            if ($drvObj -and $drvObj.Provider.Name -eq 'FileSystem' -and $drvObj.Root) {
                $resolved = Join-Path $drvObj.Root $Matches[2]
                $outProvider = $drvObj.Provider
            } else {
                Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
            }
        } else {
            Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
        }
    }

    if ($outProvider -and $outProvider.Name -ne 'FileSystem') {
        Stop-Build 'PWX1005' "Output path must target the FileSystem provider: $RawOutput"
    }
    if ([string]::IsNullOrWhiteSpace($resolved) -or (& $hasInvalidPathChars $resolved)) {
        Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
    }
    if ($resolved -match '[\\/]$') {
        Stop-Build 'PWX1005' "Output path must specify a file name, not a directory: $RawOutput"
    }

    $rest = $null
    if ($resolved.StartsWith('\\')) {
        if ($resolved -notmatch '^\\\\([^\\\/]+)\\([^\\\/]+)(?:\\(.*))?$') {
            Stop-Build 'PWX1005' "Output UNC path is invalid: $RawOutput"
        }
        $uncServer = $Matches[1]
        $uncShare  = $Matches[2]
        $rest      = $Matches[3]
        $badUncChars = [IO.Path]::GetInvalidFileNameChars()
        if ($uncServer.IndexOfAny($badUncChars) -ge 0 -or $uncShare.IndexOfAny($badUncChars) -ge 0 -or
            $uncServer -eq '.' -or $uncServer -eq '..' -or $uncShare -eq '.' -or $uncShare -eq '..') {
            Stop-Build 'PWX1005' "Output UNC path is invalid: $RawOutput"
        }
    }
    elseif ($resolved -match '^[A-Za-z]:[\\/](.*)$') {
        $rest = $Matches[1]
    }
    else {
        Stop-Build 'PWX1005' "Output path format is invalid: $RawOutput"
    }

    if ([string]::IsNullOrWhiteSpace($rest)) {
        Stop-Build 'PWX1005' "Output path must specify a file name: $RawOutput"
    }

    $segments = @($rest -split '[\\/]' | Where-Object { $_ -ne '' })
    if ($segments.Count -eq 0) {
        Stop-Build 'PWX1005' "Output path must specify a file name: $RawOutput"
    }

    $badFileNameChars = [IO.Path]::GetInvalidFileNameChars()
    foreach ($seg in $segments) {
        if ($seg.IndexOfAny($badFileNameChars) -ge 0) {
            Stop-Build 'PWX1005' "Output path contains invalid segment '$seg': $RawOutput"
        }
        if ($seg -ne '.' -and $seg -ne '..' -and $seg -match '[\s.]$') {
            Stop-Build 'PWX1005' "Output path segment cannot end with whitespace or a period: $seg"
        }
    }

    $leaf = $segments[$segments.Count - 1]
    if ($leaf -eq '.' -or $leaf -eq '..' -or $leaf -match '^\.[^.]*$') {
        Stop-Build 'PWX1005' "Output filename is invalid: $leaf"
    }
    $leafStem = if ($leaf.Contains('.')) { $leaf.Substring(0, $leaf.IndexOf('.')) } else { $leaf }
    if ([string]::IsNullOrWhiteSpace($leafStem) -or $leafStem -match '^(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
        Stop-Build 'PWX1005' "Output filename is invalid or reserved: $leaf"
    }
    $leafBaseStem = [IO.Path]::GetFileNameWithoutExtension($leaf)
    if ([string]::IsNullOrWhiteSpace($leafBaseStem) -or $leafBaseStem -match '[\s.]$') {
        Stop-Build 'PWX1005' "Output filename stem cannot be empty or end with whitespace or a period: $leaf"
    }

    try {
        $resolved = [IO.Path]::GetFullPath($resolved)
    }
    catch {
        if ($RawOutput -match '^([^\\/:]+):[\\/](.+)$') {
            $drvObj = Get-PSDrive -Name $Matches[1] -ErrorAction SilentlyContinue
            if ($drvObj -and $drvObj.Provider.Name -eq 'FileSystem' -and $drvObj.Root) {
                $resolved = Join-Path $drvObj.Root $Matches[2]
                $outProvider = $drvObj.Provider
            } else {
                Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
            }
        } else {
            Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
        }
    }

    if (Test-Path -LiteralPath $resolved -PathType Container -ErrorAction SilentlyContinue) {
        Stop-Build 'PWX1005' "Output path points to an existing directory: $resolved"
    }

    try {
        if (-not [IO.Path]::GetExtension($resolved)) { $resolved += '.exe' }
        $resolved = [IO.Path]::GetFullPath($resolved)
    }
    catch {
        if ($RawOutput -match '^([^\\/:]+):[\\/](.+)$') {
            $drvObj = Get-PSDrive -Name $Matches[1] -ErrorAction SilentlyContinue
            if ($drvObj -and $drvObj.Provider.Name -eq 'FileSystem' -and $drvObj.Root) {
                $resolved = Join-Path $drvObj.Root $Matches[2]
                $outProvider = $drvObj.Provider
            } else {
                Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
            }
        } else {
            Stop-Build 'PWX1005' "Output path is invalid: $RawOutput"
        }
    }

    if (Test-Path -LiteralPath $resolved -PathType Container -ErrorAction SilentlyContinue) {
        Stop-Build 'PWX1005' "Output path points to an existing directory: $resolved"
    }

    return $resolved
}

function Test-PwXAssetInputs {
    param(
        [string[]]$Assets,
        [System.Management.Automation.SessionState]$CallerSessionState = $ExecutionContext.SessionState
    )

    $validated = New-Object System.Collections.Generic.List[object]
    if ($null -eq $Assets -or $Assets.Count -eq 0) {
        return $validated.ToArray()
    }

    $rootNames = New-Object 'System.Collections.Generic.Dictionary[string, string]' ([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($raw in $Assets) {
        if ([string]::IsNullOrWhiteSpace($raw)) {
            Stop-Build 'PWX1014' 'Asset path cannot be empty or whitespace.'
        }

        $prov = $null
        $drv = $null
        $resolved = $null
        try {
            $resolved = $CallerSessionState.Path.GetUnresolvedProviderPathFromPSPath($raw, [ref]$prov, [ref]$drv)
        }
        catch {
            Stop-Build 'PWX1014' "Asset path is invalid: $raw"
        }

        if ($prov -and $prov.Name -ne 'FileSystem') {
            Stop-Build 'PWX1014' "Asset path must target the FileSystem provider: $raw"
        }
        if ([string]::IsNullOrWhiteSpace($resolved) -or -not (Test-Path -LiteralPath $resolved -ErrorAction SilentlyContinue)) {
            Stop-Build 'PWX1014' "Asset path not found: $raw"
        }

        $fullPath = $null
        try {
            $fullPath = [IO.Path]::GetFullPath($resolved).TrimEnd('\', '/')
        }
        catch {
            Stop-Build 'PWX1014' "Asset path is invalid: $raw"
        }

        $leaf = [IO.Path]::GetFileName($fullPath)
        if ([string]::IsNullOrWhiteSpace($leaf)) {
            Stop-Build 'PWX1014' "Asset path cannot be a drive or filesystem root: $raw"
        }

        if ($rootNames.ContainsKey($leaf)) {
            Stop-Build 'PWX1014' "Asset root name collision '$leaf' between '$($rootNames[$leaf])' and '$fullPath'."
        }
        $rootNames[$leaf] = $fullPath

        $isDir = Test-Path -LiteralPath $fullPath -PathType Container -ErrorAction SilentlyContinue
        if ($isDir) {
            try {
                $null = [IO.Directory]::GetDirectories($fullPath, '*', [IO.SearchOption]::AllDirectories)
                $nestedFiles = [IO.Directory]::GetFiles($fullPath, '*', [IO.SearchOption]::AllDirectories)
                foreach ($nf in $nestedFiles) {
                    $fs = $null
                    try {
                        $fs = [IO.File]::Open($nf, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                    }
                    finally {
                        if ($fs) { $fs.Dispose() }
                    }
                }
            }
            catch {
                Stop-Build 'PWX1014' "Asset directory is not readable: $fullPath ($($_.Exception.Message))"
            }
        }
        else {
            $fs = $null
            try {
                $fs = [IO.File]::Open($fullPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            }
            catch {
                Stop-Build 'PWX1014' "Asset file is not readable: $fullPath ($($_.Exception.Message))"
            }
            finally {
                if ($fs) { $fs.Dispose() }
            }
        }

        $validated.Add([pscustomobject]@{
            FullPath = $fullPath
            LeafName = $leaf
            IsDirectory = [bool]$isDir
        })
    }

    return $validated.ToArray()
}

function New-PwXAssetArchive {
    param(
        [string[]]$Assets,
        [Parameter(Mandatory)][string]$DestinationZipPath,
        [System.Management.Automation.SessionState]$CallerSessionState = $ExecutionContext.SessionState
    )

    $items = @(Test-PwXAssetInputs -Assets $Assets -CallerSessionState $CallerSessionState)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

    $destParent = Split-Path -Parent $DestinationZipPath
    if ($destParent -and -not (Test-Path -LiteralPath $destParent)) {
        New-Item -ItemType Directory -Path $destParent -Force | Out-Null
    }
    if (Test-Path -LiteralPath $DestinationZipPath) {
        Remove-Item -LiteralPath $DestinationZipPath -Force
    }

    $entryCount = 0
    $rootNames = New-Object System.Collections.Generic.List[string]
    $zip = [System.IO.Compression.ZipFile]::Open($DestinationZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($item in $items) {
            $rootNames.Add($item.LeafName)
            if ($item.IsDirectory) {
                $dirRootEntry = "$($item.LeafName)/"
                [void]$zip.CreateEntry($dirRootEntry)
                $entryCount++

                $basePrefix = $item.FullPath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
                $subDirs = @([IO.Directory]::GetDirectories($item.FullPath, '*', [IO.SearchOption]::AllDirectories))
                foreach ($sd in $subDirs) {
                    $relDir = $sd.Substring($basePrefix.Length).Replace('\', '/').Trim('/')
                    if ($relDir) {
                        [void]$zip.CreateEntry("$($item.LeafName)/$relDir/")
                        $entryCount++
                    }
                }

                $files = @([IO.Directory]::GetFiles($item.FullPath, '*', [IO.SearchOption]::AllDirectories))
                foreach ($f in $files) {
                    $relFile = $f.Substring($basePrefix.Length).Replace('\', '/').TrimStart('/')
                    if ($relFile) {
                        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                            $zip,
                            $f,
                            "$($item.LeafName)/$relFile",
                            [System.IO.Compression.CompressionLevel]::Optimal
                        )
                        $entryCount++
                    }
                }
            }
            else {
                [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $zip,
                    $item.FullPath,
                    $item.LeafName,
                    [System.IO.Compression.CompressionLevel]::Optimal
                )
                $entryCount++
            }
        }
    }
    finally {
        $zip.Dispose()
    }

    [pscustomobject]@{
        ArchivePath = $DestinationZipPath
        EntryCount  = $entryCount
        RootNames   = $rootNames.ToArray()
    }
}
