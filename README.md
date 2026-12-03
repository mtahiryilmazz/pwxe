# pwxe — PwX Build Engine & CLI

**Modern, ultra-fast and standalone PowerShell script to EXE build engine.**  
*Convert PowerShell scripts into native Windows executables with zero external dependencies.*

[![Latest Release](https://img.shields.io/badge/release-v2.2.0-blue.svg?style=flat-square)](https://github.com/mtahiryilmazz/pwxe/releases/latest)
[![PowerShell Gallery: pwxe](https://img.shields.io/powershellgallery/v/pwxe.svg?style=flat-square&label=PSGallery)](https://www.powershellgallery.com/packages/pwxe)
[![NuGet: pwxe](https://img.shields.io/nuget/v/pwxe.svg?style=flat-square&label=NuGet)](https://www.nuget.org/packages/pwxe)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg?style=flat-square)](https://github.com/mtahiryilmazz/pwxe/blob/main/LICENSE)
![Platform: Windows](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6.svg?style=flat-square)
![PowerShell 5.1 & 7.4+](https://img.shields.io/badge/PowerShell-5.1%20%7C%207.4%2B-5391FE.svg?style=flat-square)
![Security Audited](https://img.shields.io/badge/security-audited-success.svg?style=flat-square)

---

## 🌟 Why pwxe?

`pwxe` is the standalone compilation engine that powers [PwX Studio](https://github.com/mtahiryilmazz/pwxstudio). Designed from the ground up for command-line users, DevOps engineers, and CI/CD automation pipelines:

- **🚀 Zero External Dependencies:** No need to download unverified third-party modules or connect to PSGallery at compile time. Works 100% offline in air-gapped enterprise environments.
- **⚡ Dual Target Runtimes:**
  - **PowerShell 5.1:** Uses Windows native `csc.exe` (Roslyn / .NET Framework) to build ultra-lightweight (~500 KB) executables in under 0.5 seconds.
  - **PowerShell 7.4+:** Compiles modern scripts using `.NET 8 SDK` and `Microsoft.PowerShell.SDK`.
- **🧠 Zero-Subprocess In-Process Hosting (v2.0.0):** Option to run scripts in-memory via direct `System.Management.Automation` Runspaces (`-HostMode InProcess` or `-InProcess`), eliminating external child `powershell.exe` process invocation.
- **📦 Single-File Packaging:** Option to embed all PS7 runtime libraries into a single, self-contained `.exe`.
- **🖼️ Icon & Form Integration:** Automatic PE header icon embedding + WinForms runtime icon bootstrapping.
- **📦 Multi-Asset Bundling (`v2.2.0`):** Bundle auxiliary files with `-Assets` and read them at runtime from `$env:PWX_ASSET_DIR` with automatic temp cleanup.
- **⏱️ Execution Policies (`v2.2.0`):** Control runtime timeout (`-Timeout`, exit code `124`) and working directory (`-WorkingDirectoryPolicy`: `Caller`, `ExeDirectory`, `Temp`).
- **🛡️ Authenticode & UAC Control:** Automated code signing (HTTPS TSA + `[SecureString]`/`PSCredential` PFX + `New-SelfSignedCodeCert`) and native application manifest elevation control.

---

## Build modes and Windows options

PS7 builds include the PowerShell engine. The pwsh command is not required on the target machine.

| Mode | Target-machine requirement | Typical size |
|---|---|---:|
| SelfContained | No .NET runtime installation | Largest; single-file is commonly 100+ MiB |
| FrameworkDependent | .NET 8 Runtime; GUI requires .NET 8 Desktop Runtime | Small host or roughly 40 MiB single-file |

SelfContained remains the default. Use RuntimeMode FrameworkDependent when a smaller distribution is more important than zero runtime prerequisites. Single-file can be combined with either mode.

The engine supports x86/x64, administrator execution, DPI awareness, Windows compatibility, long paths, EXE.config generation, UTF-8/Unicode output and output suppression.

The PS7 build machine needs a .NET 8 SDK and an enabled NuGet source. The target machine only needs the runtime listed above.

> **.NET 8 LTS Lifecycle & Transition:**  
> .NET 8 LTS reaches official end of support on November 10, 2026. `pwxe` v2.1.0 ships with `Microsoft.PowerShell.SDK 7.4.7` and zero reported vulnerabilities. Ahead of the EOL milestone, a direct transition path to .NET 10 LTS is scheduled in the project roadmap.

### 🛡️ Security & Features in v2.1.0
- **In-Process Runspace Hosting (v2.0.0):** Compile Windows PowerShell 5.1 scripts to execute within memory (`-HostMode InProcess` / `-InProcess`) without spawning child processes.
- **Payload Protection & Encryption:** AES-256-CBC payload encryption (`-EncryptPayload`) with HMAC-SHA256 authenticated integrity tags (`PWXENC01` envelope). Prevents plaintext script exposure in binary inspection.
- **Machine & User Binding (DPAPI):** Optional machine binding (`-BindToMachine`) encrypts the AES key via Windows Data Protection API (DPAPI), ensuring the binary executes solely on the designated build machine and user context.
- **Authenticode Digital Code Signing:** Sign output binaries automatically via `signtool.exe` (with RFC 3161 timestamps) or fallback `Set-AuthenticodeSignature`.
- **UAC Elevation Control:** Custom manifest generation with `-ExecutionLevel asInvoker | requireAdministrator | highestAvailable`.
- **Host Error Log Isolation:** Production EXEs do not accept arbitrary error log file redirection via `PWX_ERROR_LOG`.
- **Search Path Protection:** Engine script resolution rejects untrusted paths (CWD, Downloads, Desktop) to prevent planting attacks.
- **Archive Hygiene & Zip Slip:** Clean `.nupkg` packaging excluding `bin/` and `obj/` intermediate artifacts; path-traversal prevention during zip extraction.
- **Safe Machine-Wide Installation:** Default logging points to `%LOCALAPPDATA%\pwxe\logs` preventing access denied errors in AllUsers installs.

## 📥 Installation & Usage
 
### From PowerShell Gallery (Recommended)
```powershell
# PowerShell 7+ (Modern PSResourceGet)
Install-PSResource -Name pwxe -Scope CurrentUser

# PowerShell 5.1 / PowerShellGet
Install-Module -Name pwxe -Scope CurrentUser
```

### From NuGet.org
```powershell
# Using dotnet CLI
dotnet add package pwxe

# Using NuGet CLI
nuget install pwxe
```

### From GitHub Repository
```powershell
git clone https://github.com/mtahiryilmazz/pwxe.git
Import-Module .\pwxe\pwxe.psd1
```

---

## 🚀 Usage

### 1. Simple Quick Compile (CLI)
```powershell
pwxe .\myscript.ps1 .\myapp.exe
```

### 2. Full-Featured Cmdlet (`Invoke-Pwxe`)
```powershell
Invoke-Pwxe -Source .\myscript.ps1 `
            -Output .\myapp.exe `
            -Target PS51 `
            -Mode Gui `
            -Icon .\app.ico `
            -Title "My App" `
            -CompanyName "My Company" `
            -FileVersion "1.0.0.0"
```

### 3. PowerShell 7 Single-File Build
```powershell
Invoke-Pwxe -Source .\modern.ps1 `
            -Output .\modern.exe `
            -Target PS7 `
            -Runtime SelfContained `
            -SingleFile
```

---

## 📊 Parameters

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-Source` | String | *Required* | Path to input `.ps1` script |
| `-Output` | String | `Source.exe` | Output `.exe` path |
| `-Target` | `PS51` / `PS7` | `PS51` | Target PowerShell engine |
| `-Mode` | `Console` / `Gui` | `Console` | Console window visibility |
| `-HostMode` | `Subprocess` / `InProcess` | `Subprocess` | PS51 execution host: child process (`powershell.exe`) or in-memory SMA Runspace |
| `-InProcess` | Switch | `False` | Shorthand switch for `-HostMode InProcess` |
| `-Runtime` | `SelfContained` / `FrameworkDependent` | `SelfContained` | PS7 runtime bundling (alias: `-RuntimeMode`) |
| `-Architecture` | `win-x64` / `win-x86` / `win-arm64` | `win-x64` | Target CPU architecture |
| `-SingleFile` | Switch | `False` | Embed all dependencies into single `.exe` (PS7) |
| `-EnableTrim` | Switch | `False` | **Experimental.** `PublishTrimmed`; requires `-Runtime SelfContained` (PowerShell uses reflection - test the output) |
| `-EnableUpx` | Switch | `False` | **Experimental.** UPX-compress the output if `upx` is on PATH (incompatible with `-SingleFile`; may trigger AV false positives) |
| `-AutoInstallPrereqs` | Switch | `False` | PS7: install a missing .NET SDK 8 (winget, or the official `dotnet-install.ps1`) and enable `nuget.org` if no NuGet source is enabled |
| `-PsSdkVersion` | String | `7.4.7` | `Microsoft.PowerShell.SDK` NuGet package version (PS7) |
| `-Framework` | String | `net8.0` | Target .NET framework moniker (PS7) |

> **PS7 output modes:** `SelfContained` (default) runs on any Windows machine without extra installs. `FrameworkDependent` is much smaller but needs the **.NET 8 Runtime** (GUI apps: **Windows Desktop Runtime 8**) on the target machine - `pwsh` is *not* required, the PowerShell engine ships inside the output. See [PS7-build-modes.md](https://github.com/mtahiryilmazz/pwxe/blob/main/docs/PS7-build-modes.md).

| `-Icon` | String | `$null` | Application `.ico` file path |
| `-Title` | String | Output base name | Assembly product name (alias: `-ProductName`) |
| `-Description` | String | `$null` | Assembly file description |
| `-CompanyName` | String | `$null` | Company/Publisher name |
| `-FileVersion` | String | `1.0.0.0` | Assembly file version |
| `-ProductVersion` | String | `FileVersion` | Assembly informational/product version |
| `-ExecutionLevel` | String | `asInvoker` | Manifest execution level (`asInvoker`, `requireAdministrator`, `highestAvailable`) |
| `-EncryptPayload` | Switch | `False` | Encrypt embedded script using AES-256-CBC and HMAC-SHA256 (`PWXENC01`) to prevent plaintext extraction |
| `-BindToMachine` | Switch | `False` | Lock decryption key to the current machine and user context via Windows DPAPI |
| `-CertificateThumbprint` | String | `$null` | SHA1 certificate thumbprint from Windows Cert store for signing |
| `-CertificateFile` | String | `$null` | Path to `.pfx` or certificate file for signing |
| `-CertificatePassword` | `SecureString` / `PSCredential` / `String` | `$null` | Password for `-CertificateFile` (prefer `[SecureString]` or `[PSCredential]`) |
| `-TimestampServer` | String | `https://timestamp.digicert.com` | RFC 3161 timestamp server URL (`''` disables timestamping) |
| `-LogPath` | String | Auto (`%LOCALAPPDATA%\pwxe\logs`) | Build log file output path |
| `-KeepTemp` | Switch | `False` | Preserve temporary build directory for diagnostics |
| `-TestHooks` | Switch | `False` | Enable `PWX_TESTHOOKS` (`PWX_ERROR_LOG`) test diagnostics in compiled host |
| `-Force` | Switch | `False` | Overwrite existing output |

---

## 🖥️ Desktop GUI: PwX Studio

If you prefer a modern, full-featured desktop GUI with built-in online icon search, dark mode themes, and drag-and-drop support, check out **[PwX Studio](https://github.com/mtahiryilmazz/pwxstudio)**.

---

## 🧪 Testing

[![pwxe CI](https://github.com/mtahiryilmazz/pwxe/actions/workflows/ci.yml/badge.svg)](https://github.com/mtahiryilmazz/pwxe/actions/workflows/ci.yml)

| Suite | Command | Covers |
| :--- | :--- | :--- |
| Module | `powershell.exe -ExecutionPolicy Bypass -File .\tests\Test-Module.ps1` | Manifest, exports, parameter parity, pre-build diagnostics, code signing |
| In-Process | `powershell.exe -ExecutionPolicy Bypass -File .\tests\Test-InProcessMode.ps1` | PS51 `InProcess` runspace, streaming, UI streams, `PWX_GUI` prompt guards |
| Encryption | `powershell.exe -ExecutionPolicy Bypass -File .\tests\Test-PayloadEncryption.ps1` | AES-256-CBC + HMAC-SHA256 + PS51/PS7 DPAPI machine binding |
| GUI host logic | `pwsh .\tests\Test-GuiHostLogic.ps1` | PS7 GUI host exit codes & argument binding |
| Smoke | `powershell.exe -ExecutionPolicy Bypass -File .\tests\Run-Smoke.ps1 [-SingleFile]` | PS51, PS51 InProcess, PS7 console, PS7 GUI executables |

All suites run on every push via GitHub Actions as separate checks.

## 🗺️ Roadmap

See our planned milestones, security signing, and cross-platform goals in [ROADMAP.md](https://github.com/mtahiryilmazz/pwxe/blob/main/docs/ROADMAP.md).

---

## 📄 License

This project is licensed under the [MIT License](https://github.com/mtahiryilmazz/pwxe/blob/main/LICENSE).
