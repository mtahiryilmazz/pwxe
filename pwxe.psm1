#Requires -Version 5.1
<#
    .SYNOPSIS
        pwxe - Modern, ultra-hizli ve bagimsiz PowerShell'den EXE'ye donusturme motoru (PwX Build Engine).
    .DESCRIPTION
        PowerShell 5.1 (dahili csc.exe) ve PowerShell 7.4+ (.NET 8 SDK) calisma zamanlarini destekleyen,
        sifir dis bagimlilikla calisan CLI derleme araci ve PowerShell modulu.
#>

$script:EngineBuildScript = Join-Path $PSScriptRoot 'scripts\PwX-Build.ps1'
$script:EngineCheckScript = Join-Path $PSScriptRoot 'scripts\Check-Environment.ps1'
$script:EngineHelpersScript = Join-Path $PSScriptRoot 'scripts\PwX-Helpers.ps1'
if (Test-Path -LiteralPath $script:EngineHelpersScript) {
    . $script:EngineHelpersScript
}

function Resolve-PwxeInputPath {
    param(
        [string]$Path,
        [System.Management.Automation.SessionState]$SessionState = $ExecutionContext.SessionState
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    try {
        $prov = $null
        $drv = $null
        $resolved = $SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$prov, [ref]$drv)
        if ($prov -and $prov.Name -ne 'FileSystem') {
            return $Path
        }
        return $resolved
    }
    catch {
        return $Path
    }
}

function Invoke-Pwxe {
    [CmdletBinding()]
    [Alias('pwxe', 'New-PwxeExecutable')]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Source,

        [Parameter(Position = 1)]
        [string]$Output,

        [Parameter()]
        [ValidateSet('PS51', 'PS7')]
        [string]$Target = 'PS51',

        [Parameter()]
        [ValidateSet('Console', 'Gui')]
        [string]$Mode = 'Console',

        [Parameter()]
        [Alias('RuntimeMode')]
        [ValidateSet('SelfContained', 'FrameworkDependent')]
        [string]$Runtime = 'SelfContained',

        [Parameter()]
        [ValidateSet('win-x64', 'win-x86', 'win-arm64')]
        [string]$Architecture = 'win-x64',

        [Parameter()]
        [switch]$SingleFile,

        [Parameter()]
        [string]$Icon,

        [Parameter()]
        [Alias('ProductName')]
        [string]$Title,

        [Parameter()]
        [string]$Description,

        [Parameter()]
        [string]$CompanyName,

        [Parameter()]
        [string]$FileVersion = '1.0.0.0',

        [Parameter()]
        [string]$ProductVersion,

        [Parameter()]
        [switch]$Force,

        [Parameter()]
        [string]$PsSdkVersion = '7.4.7',

        [Parameter()]
        [string]$Framework = 'net8.0',

        [Parameter()]
        [string]$LogPath,

        [Parameter()]
        [switch]$KeepTemp,

        [Parameter()]
        [switch]$TestHooks,

        [Parameter()]
        [switch]$EnableTrim,

        [Parameter()]
        [switch]$EnableUpx,

        [Parameter()]
        [switch]$AutoInstallPrereqs,

        [Parameter()]
        [ValidateSet('asInvoker', 'requireAdministrator', 'highestAvailable')]
        [string]$ExecutionLevel = 'asInvoker',

        [Parameter()]
        [string]$CertificateThumbprint,

        [Parameter()]
        [string]$CertificateFile,

        [Parameter()]
        [object]$CertificatePassword,

        [Parameter()]
        [string]$TimestampServer = 'https://timestamp.digicert.com',

        [bool]$Admin = $false,
        [bool]$Utf8 = $true,
        [bool]$Unicode = $false,
        [bool]$Dpi = $false,
        [bool]$Config = $false,
        [bool]$SupportOS = $false,
        [bool]$LongPaths = $false,
        [bool]$NoOutput = $false,
        [switch]$EncryptPayload,
        [switch]$BindToMachine,
        [ValidateSet('Subprocess', 'InProcess')][string]$HostMode = 'Subprocess',
        [switch]$InProcess,
        [Parameter()]
        [Alias('AssetPath', 'AssetPaths')]
        [string[]]$Assets,

        [Parameter()]
        [int]$Timeout = 0,

        [Parameter()]
        [ValidateSet('Inherit', 'ExecutableDirectory', 'ScriptDirectory', 'AssetDirectory')]
        [string]$WorkingDirectoryPolicy = 'Inherit'
    )

    process {
        if (-not (Test-Path -LiteralPath $script:EngineBuildScript)) {
            throw "pwxe build script not found: $script:EngineBuildScript"
        }

        $resolvedSource = Resolve-PwxeInputPath $Source $PSCmdlet.SessionState

        $bArgs = @{
            Source = $resolvedSource
            Target = $Target
            Mode   = $Mode
            Force  = $Force.IsPresent
        }

        if ($PSBoundParameters.ContainsKey('Output')) {
            if ($Output -match '[\\/]$' -or $Output -match '(^|[\\/])\.\.?$' -or $Output -match '^[^\\/:]+:(\.\.?|[\\/])?$') {
                $bArgs.Output = $Output
            }
            else {
                $bArgs.Output = Resolve-PwxeInputPath $Output $PSCmdlet.SessionState
            }
        }
        if ($Icon) { $bArgs.Icon = Resolve-PwxeInputPath $Icon $PSCmdlet.SessionState }
        if ($Title) { $bArgs.ProductName = $Title }
        if ($Description) { $bArgs.Description = $Description }
        if ($CompanyName) { $bArgs.CompanyName = $CompanyName }
        if ($FileVersion) { $bArgs.FileVersion = $FileVersion }
        if ($ProductVersion) { $bArgs.ProductVersion = $ProductVersion }
        if ($PsSdkVersion) { $bArgs.PsSdkVersion = $PsSdkVersion }
        if ($Framework) { $bArgs.Framework = $Framework }
        if ($LogPath) { $bArgs.LogPath = Resolve-PwxeInputPath $LogPath $PSCmdlet.SessionState }
        if ($KeepTemp.IsPresent) { $bArgs.KeepTemp = $true }
        if ($TestHooks.IsPresent) { $bArgs.TestHooks = $true }
        $bArgs.Admin = $Admin
        $bArgs.ExecutionLevel = $ExecutionLevel
        if ($CertificateThumbprint) { $bArgs.CertificateThumbprint = $CertificateThumbprint }
        if ($CertificateFile) { $bArgs.CertificateFile = Resolve-PwxeInputPath $CertificateFile $PSCmdlet.SessionState }
        if ($null -ne $CertificatePassword) { $bArgs.CertificatePassword = $CertificatePassword }
        if ($PSBoundParameters.ContainsKey('TimestampServer') -or $TimestampServer) { $bArgs.TimestampServer = $TimestampServer }
        $bArgs.Utf8 = $Utf8
        $bArgs.Unicode = $Unicode
        $bArgs.Dpi = $Dpi
        $bArgs.Config = $Config
        $bArgs.SupportOS = $SupportOS
        $bArgs.LongPaths = $LongPaths
        $bArgs.NoOutput = $NoOutput
        $bArgs.Architecture = $Architecture
        if ($EncryptPayload.IsPresent) { $bArgs.EncryptPayload = $true }
        if ($BindToMachine.IsPresent) { $bArgs.BindToMachine = $true }
        if ($HostMode) { $bArgs.HostMode = $HostMode }
        if ($InProcess.IsPresent) { $bArgs.InProcess = $true }
        if ($PSBoundParameters.ContainsKey('Assets') -or $PSBoundParameters.ContainsKey('AssetPath') -or $PSBoundParameters.ContainsKey('AssetPaths') -or ($Assets -and $Assets.Count -gt 0)) {
            $bArgs.Assets = @($Assets | ForEach-Object {
                if ([string]::IsNullOrWhiteSpace($_)) { $_ } else { Resolve-PwxeInputPath $_ $PSCmdlet.SessionState }
            })
        }
        $bArgs.Timeout = $Timeout
        $bArgs.WorkingDirectoryPolicy = $WorkingDirectoryPolicy

        if ($PSBoundParameters.ContainsKey('Runtime') -or $PSBoundParameters.ContainsKey('RuntimeMode')) {
            $bArgs.RuntimeMode = $Runtime
        }
        if ($SingleFile.IsPresent) { $bArgs.SingleFile = $true }
        if ($EnableTrim.IsPresent) { $bArgs.EnableTrim = $true }
        if ($EnableUpx.IsPresent) { $bArgs.EnableUpx = $true }
        if ($AutoInstallPrereqs.IsPresent) { $bArgs.AutoInstallPrereqs = $true }

        & $script:EngineBuildScript @bArgs
    }
}

function Test-PwxeEnvironment {
    [CmdletBinding()]
    param()

    if (Test-Path -LiteralPath $script:EngineCheckScript) {
        & $script:EngineCheckScript
    } else {
        [pscustomobject]@{
            PSVersion = $PSVersionTable.PSVersion.ToString()
            HasDotnet = [bool](Get-Command dotnet -ErrorAction SilentlyContinue)
            EngineScript = $script:EngineBuildScript
        }
    }
}

Export-ModuleMember -Function 'Invoke-Pwxe', 'Test-PwxeEnvironment', 'New-SelfSignedCodeCert', 'Get-PwxeTimestampPresets' -Alias 'pwxe', 'New-PwxeExecutable'
