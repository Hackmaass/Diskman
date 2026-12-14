<div align="center">

# Diskman

**Find out why your Windows drive is full, free space safely, and move big apps to another drive. One PowerShell script, nothing to install.**

[![Platform](https://img.shields.io/badge/tested%20on-Windows%2011-0078d4?style=for-the-badge&logo=windows&logoColor=white)](https://microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/tested%20with-Windows%20PowerShell%205.1-5391fe?style=for-the-badge&logo=powershell&logoColor=white)](https://learn.microsoft.com/powershell/)
[![Dependencies](https://img.shields.io/badge/dependencies-none-2ea44f?style=for-the-badge)](#how-it-is-built)
[![License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)

[Run it](#run-it) •
[What it does](#what-it-does) •
[What it cleans](#what-it-cleans) •
[How it keeps you safe](#how-it-keeps-you-safe) •
[FAQ](#faq) •
[Development](#development)

</div>

---

Diskman scans your Windows drive (usually `C:`) once and accounts for every byte of used space. For each big folder it tells you what it is and what to do: clean a cache, run a safe command, uninstall an app, move it to another drive, or leave it alone. It finds space that Windows' own tools miss (browser and app caches, GPU shader caches, developer package stores, crash dumps, Docker and WSL disks) and never touches anything it does not recognise.

<table>
<tr>
<td align="center" width="25%"><b>43</b><br><sub>cleanup targets, plus detected app caches</sub></td>
<td align="center" width="25%"><b>Move apps</b><br><sub>to another drive, no reinstall</sub></td>
<td align="center" width="25%"><b>1 script</b><br><sub>no installer, no services, no dependencies</sub></td>
<td align="center" width="25%"><b>Fail-closed</b><br><sub>when in doubt, it does nothing</sub></td>
</tr>
</table>

## Run it

Open **PowerShell as Administrator** (Start menu, type `PowerShell`, right-click, *Run as administrator*) and paste:

```powershell
irm https://raw.githubusercontent.com/Hackmaass/Diskman/main/release/diskman.ps1 | iex
```

That is all. `irm` downloads the script and `iex` runs it; the Diskman window opens and starts scanning in the background. Nothing is installed and nothing is deleted until you confirm it.

- **Administrator is optional.** Without it, Diskman still scans and cleans everything in your user profile and can move apps installed just for you; system areas are skipped and the window tells you what an administrator session would add. Use **Restart as Administrator** in the window at any time.
- **Execution policy does not block it.** The one-liner runs the script text directly, so you do not need to change your execution policy.
- **Windows PowerShell 5.1 is enough.** It is built in to Windows 10 and 11.

### Prefer to check the script first?

The one-liner runs whatever is on `main` right now, with your administrator rights. To review before running, download it, read it, check its hash, then start it:

```powershell
$base = "https://raw.githubusercontent.com/Hackmaass/Diskman/main/release"
Invoke-WebRequest "$base/diskman.ps1" -OutFile diskman.ps1 -UseBasicParsing
$expected = ((Invoke-RestMethod "$base/diskman.ps1.sha256" -UseBasicParsing) -split '\s+')[0]
if ((Get-FileHash .\diskman.ps1 -Algorithm SHA256).Hash -ieq $expected) {
    powershell -NoProfile -STA -ExecutionPolicy Bypass -File .\diskman.ps1
} else { Write-Error "Hash mismatch - do not run" }
```

> [!NOTE]
> The hash proves the download was not corrupted. It comes from the same place as the script, so it does not prove the code is trustworthy: reading the script (or pinning a reviewed commit in the URL) does that.

### Run from a clone

```powershell
git clone https://github.com/Hackmaass/Diskman.git
cd Diskman
.\run.bat                                                         # asks for administrator, then opens Diskman
powershell -STA -ExecutionPolicy Bypass -File .\src\app.ps1       # or run the source directly, without elevation
```

### Requirements

| | |
| :--- | :--- |
| **Windows** | Tested on Windows 11. Windows 10 (1809 or later) uses the same Windows features and is expected to work, but has not been tested. |
| **PowerShell** | Windows PowerShell 5.1 (built in). PowerShell 7 has not been tested. |
| **Rights** | Administrator optional; needed for system areas (`C:\Windows\Temp`, servicing logs, kernel dumps), compacting Docker/WSL disks, and moving apps from Program Files. |

---

## What it does

```
+-------------------------------------------------------------------------------------------------+
| Diskman  |  Free up space on the C: drive                    [Restart as Administrator] [Rescan]   |
| Total 220.4 GB   Used 211.0 GB   Free 9.4 GB   C: Windows [||||||||||||||||||.] 95.7% used - Critical|
+-------------------------------------------------------------------------------------------------+
| [ Overview ] [ Cleaner ] [ Space Explorer ] [ Large Files ] [ Move Apps ] [ File Inspector ]      |
|                                                                                                   |
|  9.42 GB free of 220.4 GB. Critically low. About 8.8 GB can be freed safely right now.            |
|  WHERE YOUR SPACE WENT  [Apps 48%][Dev tools 21%][Windows 18%][Files 2%][Caches][Protected 7%]    |
|  BIGGEST FOLDERS                                      |  [ Free 8.8 GB safely ]                   |
|   C:\Windows\WinSxS        17.9 GB  Component cleanup  |  RECOMMENDED ACTIONS                      |
|   ~\AppData\Local\Docker   16.4 GB  Prune Docker data  |   Windows User Temp   6.9 GB  [Clean...]  |
|   ~\AppData\Local\Temp      6.9 GB  Clean (Safe)       |   Docker Desktop data 16.4 GB [Prune...]  |
|   C:\Program Files\...Remix 10.0 GB  Uninstall          |  WINDOWS-MANAGED SPACE  swapfile, ...     |
+-------------------------------------------------------------------------------------------------+
| Activity log (also saved to %LOCALAPPDATA%\Diskman\logs)                                          |
+-------------------------------------------------------------------------------------------------+
```

### 🧭 Overview

Answers "why is my drive full?" in one screen: a verdict, a bar showing where the space went (apps, developer tools, Windows, your files, caches, protected space), the biggest folders with advice for each, and ranked actions. **Free space safely** cleans only Safe items, with one confirmation. Space only an administrator can see (shadow copies, protected areas) appears as its own labelled row instead of disappearing. After every clean, Diskman shows how free space really changed, before and after.

### 🧹 Cleaner

43 known cleanup targets across Windows, games and GPU drivers, developer tools and desktop apps, each with its size, file count and a safety tier (Safe, Optional, Advanced). Selecting a row explains what is deleted, why it is safe, and what happens afterwards. Diskman also **detects the caches of apps installed for you** (every Chromium browser profile, Firefox and Thunderbird, Electron apps, VS Code-family editors) by what is inside a folder, never by its name, so an unrelated folder called `Cache` stays out.

### 🗂️ Space Explorer

Drill through the whole drive's size tree with a breadcrumb. Every folder gets advice from a rules table: **Clean**, **Command** (a fixed allow-list such as `docker system prune`), **Uninstall**, **Review**, or **Windows-managed**. Folders no rule knows still get plain guidance based on where they sit (installed program, game, your files, tool data), which can only ever say *uninstall in Settings*, *review* or *keep*, never delete.

**Docker and WSL disks.** Their `.vhdx` files grow but never shrink. As administrator, with Docker Desktop and WSL stopped, Diskman can compact them to return space already freed inside. Disks are found only through Docker's own paths and WSL's registration, never by searching, so other virtual machines are never touched.

### 📦 Large Files

Finds big files (over 100 MB, 500 MB, 1 GB or 5 GB) and sorts them into installers, disk images, archives, media, AI models and temporary downloads. Send them to the Recycle Bin (recoverable) or delete permanently. Installed apps, game libraries, virtual machines, cloud placeholders and synced folders are never listed.

### 🚚 Move Apps

Moves installed programs to another drive **without reinstalling**. Diskman copies the program to `<drive>:\Diskman Moved Apps\...`, checks every file and byte, then puts a link (a directory junction) at the old location. Windows follows the link, so shortcuts, settings, updates and the uninstaller keep working exactly as before. **Move back** undoes it at any time, also after Diskman restarts.

- Offered: programs in `Program Files`, `Program Files (x86)` (needs administrator) and `AppData\Local\Programs` (installed just for you).
- Never offered: Windows, Microsoft and driver software (NVIDIA, Intel, AMD, Realtek...), Store apps and game libraries (move those from Settings or the game launcher), programs that run a Windows service, folders shared by several programs, and folders that contain links. The Status column says why.
- Target drives must be NTFS drives **inside the PC** (SATA, NVMe, SAS, RAID). USB sticks, external disks, SD cards, network and virtual drives are never offered, because the program would stop working when the drive is gone.
- Close the program first. If any file is still in use, nothing changes. If an app's own updater later puts it back on C:, the tab says so and points to the old copy so you can delete it.

### 🔍 File Inspector

File-by-file review of any cleanup category: names, sizes, paths and dates. Show a file in Explorer, delete single files, or clean the whole category.

### 🧾 Audit log

Every scan, deletion, command and move is written to `%LOCALAPPDATA%\Diskman\logs\diskman-yyyyMMdd.log`, so there is a record after the window closes.

---

## What it cleans

Every target has one of three safety tiers:

| Tier | Selected by default | Meaning |
| :--- | :---: | :--- |
| 🟢 **Safe** | ✅ | Temporary files and caches that programs rebuild on their own. |
| 🟡 **Optional** | — | Package stores and build caches. Safe to delete, but rebuilding or downloading again costs time or bandwidth. |
| 🔴 **Advanced** | — | Windows servicing caches. Cleaned only after checking that Windows Update and servicing are idle. |

<details>
<summary><b>🖥️ System</b> — 11 targets</summary>
<br>

| Target | Tier | Path / Description |
| :--- | :---: | :--- |
| Windows User Temp | 🟢 Safe | `%LOCALAPPDATA%\Temp` |
| Windows System Temp | 🟢 Safe | `C:\Windows\Temp` |
| Crash Dumps & Minidumps | 🟢 Safe | `%LOCALAPPDATA%\CrashDumps` |
| Windows Error Reports (WER) | 🟢 Safe | `%LOCALAPPDATA%\Microsoft\Windows\WER` |
| Windows CBS Servicing Logs | 🟢 Safe | `C:\Windows\Logs\CBS` |
| DISM Servicing Logs | 🟢 Safe | `C:\Windows\Logs\DISM` |
| System Error Reports (all users) | 🟢 Safe | `C:\ProgramData\Microsoft\Windows\WER` (administrator) |
| Live Kernel Reports | 🟢 Safe | `C:\Windows\LiveKernelReports`: driver hang dumps, often 1-2 GB each (administrator) |
| Blue Screen Minidumps | 🟢 Safe | `C:\Windows\Minidump` (administrator) |
| Windows Update Download Cache | 🔴 Advanced | `C:\Windows\SoftwareDistribution\Download` |
| Delivery Optimization Chunks | 🔴 Advanced | `C:\Windows\SoftwareDistribution\DeliveryOptimization` |

</details>

<details>
<summary><b>🎮 Gaming & GPU</b> — 13 targets</summary>
<br>

| Target | Tier | Path / Description |
| :--- | :---: | :--- |
| NVIDIA DXCache | 🟢 Safe | NVIDIA DirectX shader cache |
| NVIDIA GLCache | 🟢 Safe | NVIDIA OpenGL/Vulkan shader cache |
| DirectX Shader Cache (D3DSCache) | 🟢 Safe | Global Direct3D shader cache |
| AMD Radeon Shader Cache | 🟢 Safe | `%LOCALAPPDATA%\AMD\DxCache` |
| Intel Graphics Shader Cache | 🟢 Safe | `%LOCALAPPDATA%\Intel\ShaderCache` |
| Steam Web & HTTP Cache | 🟢 Safe | Embedded Chromium assets (`htmlcache`) |
| Epic Games Launcher Cache | 🟢 Safe | Storefront assets and web views |
| EA Desktop / Origin Cache | 🟢 Safe | UI media and temporary store cache |
| Ubisoft Connect Cache | 🟢 Safe | Client cache and store artwork |
| Battle.net Agent Cache | 🟢 Safe | Patcher cache and staging metadata |
| Riot Client Logs | 🟢 Safe | Diagnostic session logs (League of Legends, Valorant) |
| Unreal Engine DDC | 🟡 Optional | Derived Data Cache (textures, compiled shaders) |
| Unity Package Cache | 🟡 Optional | Asset store downloads and package manager tarballs |

</details>

<details>
<summary><b>🛠️ Developer</b> — 10 targets</summary>
<br>

| Target | Tier | Path / Description |
| :--- | :---: | :--- |
| Python pip Cache | 🟢 Safe | Downloaded wheel binaries and tarballs |
| Node.js npm Cache | 🟢 Safe | `%APPDATA%\npm-cache` |
| Yarn Package Cache | 🟢 Safe | `%LOCALAPPDATA%\Yarn\Cache` |
| npx Package Cache | 🟡 Optional | `%LOCALAPPDATA%\npm-cache\_npx` (tools started with npx run from here) |
| Electron Download Cache | 🟡 Optional | `%LOCALAPPDATA%\electron\Cache` |
| Python uv Cache | 🟡 Optional | `%LOCALAPPDATA%\uv\cache` (tools started with uvx run from here) |
| Playwright Browsers | 🟡 Optional | `%LOCALAPPDATA%\ms-playwright` (reinstall with `npx playwright install`) |
| NuGet Package Cache | 🟡 Optional | Global package store (`%USERPROFILE%\.nuget\packages`) |
| Gradle Build Cache | 🟡 Optional | Dependency jars and wrapper zip archives |
| Rust Cargo Registry Cache | 🟡 Optional | Downloaded `.crate` archives |

</details>

<details>
<summary><b>🌐 Apps & Web</b> — 8 targets</summary>
<br>

| Target | Tier | Path / Description |
| :--- | :---: | :--- |
| Google Chrome Cache | 🟢 Safe | Web assets only; passwords and cookies are protected |
| Microsoft Edge Cache | 🟢 Safe | Web assets only; passwords and cookies are protected |
| Brave Browser Cache | 🟢 Safe | Web assets only; wallets and keys are protected |
| Discord Media Cache | 🟢 Safe | Server emojis, avatars, and voice buffers |
| Spotify Track Storage | 🟡 Optional | Cached audio streams and offline track downloads |
| VS Code Cache | 🟢 Safe | V8 code cache and webview buffers |
| Adobe Media Cache | 🟢 Safe | Premiere / After Effects peak and conformed audio files |
| Telegram Desktop Cache | 🟡 Optional | Media cache (all media remains available in the cloud) |

</details>

<details>
<summary><b>🗑️ Recycle Bin</b> — 1 target</summary>
<br>

| Target | Tier | Path / Description |
| :--- | :---: | :--- |
| Windows Recycle Bin | 🟡 Optional | Permanently empties the Recycle Bin on the Windows drive (never pre-selected) |

</details>

---

## How it keeps you safe

Diskman is **fail-closed**: any path it cannot resolve, any permission error, any check that cannot complete means the item is skipped. When in doubt, it does nothing.

| Guard | What it does |
| :--- | :--- |
| **You confirm everything** | Nothing is deleted or moved without a confirmation dialog, and every dialog defaults to *No*, so pressing Enter never deletes. |
| **Protected Windows areas** | Deny-lists block `WinSxS`, `servicing`, `System32` (including `catroot`, `wbem\Repository`, `config`), `Boot`, `EFI` and `System Volume Information`. Windows' own space (WinSxS, hibernation, paging file) is only ever handled by Windows' own commands. |
| **Links are never followed** | Junctions and symbolic links are detected and never walked into, so a cleanup can never reach through a link into another folder. A cleanup target that is itself a link is skipped. |
| **Windows Update must be idle** | Before touching update caches, Diskman checks for running transfers and pending reboots. If servicing is active or cannot be checked, it skips. Services are never stopped. |
| **Your files and passwords** | Bulk cleanup never enters `Documents`, `Desktop`, `Downloads`, `Pictures`, `Music`, `Videos` or `OneDrive`. Browser password, cookie and history stores are always blocked. |
| **Cloud-synced folders** | Deleting inside a synced folder deletes the cloud copy too, so OneDrive and every client registered with Windows (such as Dropbox and iCloud) are blocked. A Google Drive mirror folder is not registered with Windows, so it is not detected. |
| **Large Files gate** | Lists files you choose one by one, but never under `Windows`, `Program Files`, `ProgramData`, `AppData`, game libraries, virtual machine folders or synced folders. |
| **Moving apps is all or nothing** | The original folder is deleted only after the copy matches file for file and byte for byte and the link opens the copy. A file in use, a copy error or a failed link undoes every step. A move cannot be stopped halfway and Diskman will not close during one. Move back works the same way and refuses if the app has become a normal folder again, deleting nothing. |
| **Moved apps stay protected** | A new folder on a second drive normally lets any user change it. Diskman makes `Diskman Moved Apps` owned by Administrators, gives each moved app the permissions of the folder it came from, and refuses to place a Program Files app in any folder another user created or linked. |
| **Works when the drive is full** | When C: has no room left for PowerShell's temporary files, Diskman prepares its scanners on another drive that has room, then removes what it made. If PowerShell is restricted by policy, it stops with a plain explanation. |
| **Elevated scripts cannot be swapped** | The diskpart script used to compact Docker/WSL disks is locked and its content verified before diskpart runs it. |
| **Honest numbers** | Space freed is measured after deletion, never estimated. Files in use are skipped and reported. |

---

## FAQ

**Is it safe to run as administrator?**
Diskman only deletes what is on its lists or what you pick yourself, and asks first every time. Run it without administrator if you prefer; you can elevate later from inside the window.

**Do I need to keep the window open while it works?**
Yes. Scans run in the background and can be cancelled; cleaning and moving show their progress in the log.

**My antivirus complained about `irm | iex`.**
Some security tools flag any script run straight from the internet. Use the *check the script first* steps above to download and inspect it.

**A moved app stopped working after I removed a drive.**
The app lives on the drive you moved it to. Put the drive back, then use **Move back** if you plan to remove it.

**How do I uninstall Diskman?**
There is nothing installed. Optionally delete `%LOCALAPPDATA%\Diskman` (logs and the list of moved apps). If you moved apps, move them back first, or keep that folder so Diskman still knows about them.

---

## How it is built

Only components that ship with Windows: Windows PowerShell 5.1, WPF for the window, and two small C# helpers compiled at start-up for fast folder sizing. The release is a single script produced by `Compile.ps1`.

```
Diskman/
├── src/
│   ├── modules/
│   │   ├── 00-Utils.ps1             # Path safety engine, servicing checks, cloud-sync detection, start-up checks
│   │   ├── Get-DriveMetrics.ps1     # Drive capacity and status
│   │   ├── Scan-DriveTree.ps1       # One-pass size tree (compiled walker), accounting and categories
│   │   ├── Get-SpaceRules.ps1       # What each big folder is, the verdict, and the command allow-list
│   │   ├── Get-SystemSpace.ps1      # Swap and paging files, hibernation, shadow copies, WinSxS
│   │   ├── Invoke-SmartCleanup.ps1  # Cleanup targets, scanner and cleaning
│   │   ├── Find-AppCaches.ps1       # Detects installed apps' cache folders by their structure
│   │   ├── Invoke-DiskCompact.ps1   # Docker and WSL virtual disk compaction
│   │   ├── Move-InstalledApps.ps1   # Move Apps: discovery, move, move back, records
│   │   ├── Invoke-ShellActions.ps1  # Explorer and Recycle Bin
│   │   └── Find-LargeFiles.ps1      # Large file search and classification
│   ├── xaml/MainWindow.xaml         # The window: layout and styles
│   └── app.ps1                      # Window controller and background jobs
├── release/
│   ├── diskman.ps1                  # The single-file release (what the one-liner runs)
│   └── diskman.ps1.sha256           # Its checksum
├── tools/
│   ├── Invoke-GuiSmoke.ps1          # Runs the real window end to end and takes screenshots
│   └── Measure-Contrast.ps1         # Checks text/background contrast of every colour pair
├── Compile.ps1                      # Builds release/diskman.ps1
├── test_verify.ps1                  # Test suite
└── run.bat                          # Launcher that asks for administrator
```

---

## Development

**Test suite.** Safety barriers, servicing detection, sandboxed cleaning, the space analyzer, app cache detection, Move Apps (move, move back, files in use, rollback, refusals, permissions), window wiring, syntax, and a fresh build of the release:

```powershell
powershell -NoProfile -STA -ExecutionPolicy Bypass -File .\test_verify.ps1
```

**End-to-end run.** Opens the real window, cleans and moves sandbox folders through the same code paths as the buttons, tests cancelling, and saves screenshots of every tab:

```powershell
powershell -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\Invoke-GuiSmoke.ps1 -OutDir "$env:TEMP\diskman-smoke"
```

**Build the release** (the test suite also does this):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Compile.ps1
```

> [!NOTE]
> Rebuild after any change under `src/`: the one-liner serves `release/diskman.ps1` directly.

---

## Contributing

Contributions are welcome. A new cleanup target is one definition block in `Get-CleanableTargets` in [`src/modules/Invoke-SmartCleanup.ps1`](src/modules/Invoke-SmartCleanup.ps1); a new folder rule is one entry in [`src/modules/Get-SpaceRules.ps1`](src/modules/Get-SpaceRules.ps1). Only paths verified on a real machine may become cleanup targets.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the target format, tests and conventions. Report security issues as described in [SECURITY.md](SECURITY.md).

---

<div align="center">

Released under the [MIT License](LICENSE).

</div>
