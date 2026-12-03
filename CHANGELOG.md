# pwxe — Changelog

All notable changes to the `pwxe` (PwX Build Engine & CLI) project are documented in this file.

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)  
Versioning: Semantic Versioning  
Project: pwxe — Standalone PowerShell to EXE Build Engine

---

## [2.2.0] - 2026-12-03
### Added
- Multi-asset bundling (`-Assets`) exposing runtime assets via `$env:PWX_ASSET_DIR` with automatic temp cleanup.
- Execution policies: `-Timeout` (seconds, exits `124` on timeout) and `-WorkingDirectoryPolicy` (`Caller`, `ExeDirectory`, `Temp`).
- `New-SelfSignedCodeCert` exported cmdlet for 1-click local code signing certificate generation.

## [2.1.0] — 2026-11-30

### Fixed
- **Module ↔ Engine Contract Parity (`Invoke-Pwxe` ↔ `PwX-Build.ps1`):** Aligned `-Target` default to `'PS51'` in `PwX-Build.ps1`, added `-PsSdkVersion`, `-Framework`, `-LogPath`, `-KeepTemp`, and `-TestHooks` to `Invoke-Pwxe`, added `[Alias('RuntimeMode')]` and `[Alias('ProductName')]`, removed the hardcoded `$ProductVersion = '1.0.0.0'` default so `PwX-Build.ps1` falls back to `$FileVersion`, forwarded `-SingleFile`, `-EnableTrim`, `-EnableUpx`, `-AutoInstallPrereqs`, and `-RuntimeMode` unconditionally for pre-build validation, and populated `Mode`, `Signed`, and `Timestamped` on the build result object.
- **Pre-Build Parameter Validation:** Added fail-fast pre-build diagnostics in `PwX-Build.ps1` for incompatible combinations (`PWX1010` `-BindToMachine` without `-EncryptPayload`, `PWX1011` `-InProcess`/`-HostMode InProcess` with `-Target PS7`, `PWX1012` PS7-only options with `-Target PS51`, `PWX3007` `-EnableTrim` without `SelfContained`, and `PWX1013` `-EnableUpx` with `-SingleFile`).
- **PS 5.1 DPAPI Protection & UTF-8 BOM:** Loaded `System.Security` via `Add-Type` inside `Protect-PwXPayload` before `[System.Security.Cryptography.ProtectedData]::Protect` (fixing PS 5.1 `-BindToMachine`) and normalized all `.ps1`/`.psm1`/`.psd1` files under `pwxe/` to UTF-8 with BOM.
- **PS 5.1 `InProcess` Host Hardening (`Stub.cs` & `PwX-Build.ps1`):** Set `InitialSessionState.ExecutionPolicy = Bypass`, added live stdout/stderr streaming via `PSDataCollection<PSObject>` + `DataAdded` synchronized by `PwxInProcessUI.ConsoleLock`, added safe console color/verbose/debug/progress handling and `PWX_GUI`/`PWX_NO_OUTPUT` suppression, rejected interactive prompts with `NotSupportedException` in `PWX_GUI`, reported `ps.Streams.Error[0]` via `Fatal` in `PWX_GUI`, aligned `finally` console code page restoration, and enabled `/define:PWX_TESTHOOKS` + `PWX_ERROR_LOG` under `#if DEBUG || PWX_TESTHOOKS`.
- **Authenticode Signing Hardening (`Invoke-CodeSign`):** Switched `-TimestampServer` default to `'https://timestamp.digicert.com'`, added `[object]` support (`[SecureString]`/`[PSCredential]`/`[string]`) for `-CertificatePassword`, eliminated plaintext `/p` CLI arguments by using ephemeral `Cert:\CurrentUser\My` store import + `signtool /sha1` cleaned up in `finally`, and added pre-sign checks for `HasPrivateKey`, certificate validity period, and Code Signing EKU (`1.3.6.1.5.5.7.3.3`).

## [2.0.0] — 2026-10-27

### Added
- **Grand Final Major Release:** Reached full maturity across the entire compilation engine with 100% CI automated test coverage.
- **In-Process Runspace Hosting (`-HostMode InProcess` / `-InProcess`):** Zero-subprocess in-memory execution mode for Windows PowerShell 5.1 target via native `System.Management.Automation` Runspaces.
- **Enterprise Payload Protection (`-EncryptPayload` / `-BindToMachine`):** AES-256-CBC + HMAC-SHA256 authenticated encryption (`PWXENC01`) and Windows DPAPI hardware/user machine locking.
- **Authenticode Digital Code Signing:** Seamless RFC 3161 timestamped binary signing via `-CertificateThumbprint` or `-CertificateFile`.
- **UAC Manifest Elevation:** Direct `asInvoker`, `requireAdministrator`, and `highestAvailable` application manifest generation.

### Fixed
- **PS5.1 Crypto Type Compatibility:** Fixed `[ushort]` to `[uint16]` in `PwX-Build.ps1` for native Windows PowerShell 5.1 type system compatibility.
- **In-Process Console Code Page:** Initialized native console code page `SetConsoleOutputCP(65001)` and UTF-8 encoding in `Stub.cs` for In-Process mode.
- **UTF-8 BOM Test Suite Normalization:** Normalized UTF-8 BOM encoding across test suites for deterministic execution in non-Turkish CI environments.

## [1.9.0] — 2026-10-27

### Added
- **In-Process Runspace Hosting (`-HostMode InProcess` / `-InProcess`):** Added zero-subprocess in-memory execution mode for Windows PowerShell 5.1 target.
  - Scripts execute directly inside an in-memory `Runspace` with `System.Management.Automation` instead of spawning a separate `powershell.exe` child process.
  - Eliminates process creation overhead and hides execution from external process monitors.
  - High-fidelity parameter binding via AST parser (`ScriptArguments.Apply`), full exit code propagation (`exit N`), Unicode/Turkish character fidelity, and complete AES-256 encrypted payload compatibility.
  - Backward compatibility guaranteed: defaults to proven `Subprocess` launcher mode.
- **Automated Verification:** Added `tests/Test-InProcessMode.ps1` and updated `tests/Run-Smoke.ps1`.

## [1.8.0] — 2026-10-26

### Added
- **Payload Protection & Encryption:** Added `-EncryptPayload` and `-BindToMachine` parameters to `Invoke-Pwxe` and `scripts/PwX-Build.ps1`.
  - Scripts are protected using AES-256-CBC with randomized IVs and HMAC-SHA256 authenticated integrity tags (`PWXENC01` envelope).
  - Eliminates plaintext script extraction from compiled PE binary files.
  - Optional Windows DPAPI machine binding (`-BindToMachine`) locks executable decryption keys to the current machine and user context.
  - Ephemeral runtime in-memory execution and temporary runtime file cleanup.
- **Automated Verification:** Added `tests/Test-PayloadEncryption.ps1` with 7 end-to-end tests covering encrypted PS5.1, DPAPI machine-bound, and PS7 single-file encrypted builds.

### Fixed
- **Smoke Test Pipeline Encoding:** Improved standard console output decoding resilience for Turkish and Unicode characters in `tests/Run-Smoke.ps1`.

## [1.7.1] — 2026-10-26

### Fixed
- **Engine Reliability & Deployment Sync:** Updated core packaging with clean standalone module layout, refreshed dependencies, and full PwX Studio GUI engine synchronization.
- **Documentation & Research:** Integrated v1.8.0 Payload Protection specification and in-process hybrid research into `docs/`.

## [1.7.0] — 2026-10-26

### Added
- **Authenticode Digital Code Signing:** Added `-CertificateThumbprint`, `-CertificateFile`, `-CertificatePassword`, and `-TimestampServer` parameters to `Invoke-Pwxe` and `PwX-Build.ps1`. Automatically signs generated binaries using `signtool.exe` (with RFC 3161 timestamps) with seamless fallback to native `Set-AuthenticodeSignature` (zero external dependencies).
- **UAC Execution Level Manifest Control:** Added `-ExecutionLevel` parameter supporting `asInvoker`, `requireAdministrator`, and `highestAvailable`. Directly embeds UAC elevation controls into the native Windows application manifest (`app.manifest`) without external tool requirements.
- **Automated Verification Tests:** Added comprehensive end-to-end tests `M-010` and `M-011` covering execution levels and self-signed code signing in `Test-Module.ps1`.

## [1.6.4] — 2026-10-21

### Security & Hardening
- **Host Error Handling Isolation:** Wrapped `PWX_ERROR_LOG` fatal error interception in `#if DEBUG || PWX_TESTHOOKS` preprocessor conditions to prevent arbitrary file append vulnerabilities in elevated release EXEs.
- **Safe Log Directory:** Changed default engine log directory to `%LOCALAPPDATA%\pwxe\logs` (with `%TEMP%` fallback) to prevent permission failures in machine-wide (`-Scope AllUsers`) module installations.
- **SDK & Dependency Updates:** Bumped `Microsoft.PowerShell.SDK` to `7.4.7`. Verified package vulnerability status.
- **Download Integrity Verification:** Added Authenticode digital signature and file size validation to `dotnet-install.ps1` in `Install-DotnetSdk8`.
- **Package Hygiene:** Added explicit exclude filters in `pwxe.nuspec` for `bin/`, `obj/`, and temporary files to prevent packaging intermediate build artifacts.
- **Publishing Key Protection:** Secured `Publish-Package.ps1` and CI workflows against leaking NuGet/PSGallery API keys in process lists or inline script strings.

### Fixed
- **Architecture Validation:** Added `win-x86` to `Invoke-Pwxe`'s `-Architecture` parameter validation set.
- **English Standardization:** Normalized all CLI diagnostic and error messages across module and publishing scripts to English.
