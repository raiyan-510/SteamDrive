<!--
  SteamDrive README
  Product overview, real installation behaviour, and screenshot showcase.
-->

<div align="center">

# STEAMDRIVE

### Your Steam library. One USB away.

A keyboard-driven Steam game launcher that lives on a USB drive.
Connect your registered drive, open your library, and launch games already installed on the PC.

<br>

**Portable launcher · Automatic USB detection · Terminal interface · Background artwork**

<br>

</div>

---

## The idea

SteamDrive turns a selected USB data drive into a convenient launcher for your existing Steam library.

Instead of searching through Steam every time, SteamDrive gives you a focused, keyboard-controlled library. It detects games installed on the computer, displays their details and cover artwork, and launches your selection through Steam.

The launcher is stored on your USB drive. A small background watcher on your Windows account detects when that registered drive is connected and opens SteamDrive automatically. The repository includes the [USB folder files](USB/) for inspection, including the launcher script and an example device marker.

> **Important:** SteamDrive does not make Steam games portable. Your games must already be installed on the computer you are using. It does not copy game files to the USB drive or install Steam for you.

## See SteamDrive

<div align="center">

<img src="assets/forza-horizon-5.png" alt="SteamDrive displaying Forza Horizon 5 in the game library" width="88%">

<sub><strong>FORZA HORIZON 5</strong></sub>

<br><br>

<img src="assets/euro-truck-simulator-2.png" alt="SteamDrive displaying Euro Truck Simulator 2 in the game library" width="88%">

<sub><strong>EURO TRUCK SIMULATOR 2</strong></sub>

<sub>The library interface, game selection, and cover-art preview.</sub>

</div>

### A closer look

SteamDrive uses a two-panel terminal layout. Your installed games appear in the library panel, while the details panel shows information about the selected title.

<div align="center">

<img src="assets/library-panel.png" alt="SteamDrive library panel showing installed Steam games" width="88%">

<sub><strong>YOUR LIBRARY</strong></sub>

<br><br>

<img src="assets/game-details-ets2.png" alt="SteamDrive game details panel with Euro Truck Simulator 2 artwork" width="88%">

<sub><strong>GAME DETAILS</strong></sub>

</div>

## What happens when you install it?

The installer prepares the USB drive and your current Windows user account. Here is what it configures:

| Location | What SteamDrive adds |
|---|---|
| Selected USB drive | A `SteamUSBLauncher` folder containing the launcher and a device identity marker |
| Windows Startup folder | A short shortcut that starts the local USB-insertion watcher when you sign in |
| `%LOCALAPPDATA%\SteamDrive\Watchers` | Separate per-device PowerShell watcher scripts |
| `%LOCALAPPDATA%\SteamDrive` | Watcher logs and local application data |
| `%LOCALAPPDATA%\SteamDrive\Artwork` | Downloaded game cover artwork |

After installation:

1. Safely eject the USB drive.
2. Reconnect that same registered USB drive.
3. The background watcher detects it and opens SteamDrive.
4. SteamDrive scans accessible Steam library folders.
5. Select a game and press **Enter** to request its launch through Steam.

The watcher is installed as a separate PowerShell file under `%LOCALAPPDATA%\SteamDrive\Watchers`; the Startup shortcut contains only a short `-File` reference, not an embedded Base64 copy of the watcher. The [watcher script template](Watchers/SteamDrive-Watcher.ps1) is included in this repository so you can inspect the code and see what runs in the background. The installer fills in the registered USB's device-specific identity values when it creates the local watcher file. Reinstalling the same registered USB replaces its watcher file and reuses its device-specific shortcut. The watcher is configured for the Windows user account where you install SteamDrive. To get automatic USB detection on another PC or Windows account, run the installer there too.

### What it does not do

- It does not copy, move, or install your Steam games.
- It does not install or replace the Steam client.
- It does not format, repartition, or erase the USB drive.
- It does not create a system-wide Windows service.
- It does not make locally cached artwork or the watcher follow you automatically to another PC.

## Installation

### Requirements

- Windows 10 or newer.
- Windows PowerShell 5.1 or newer.
- Steam installed, with its library folders accessible.
- A writable USB data volume with at least 512 MB available.
- Internet access for downloading game artwork.
- Windows Terminal 1.22 or newer for the artwork-preview rendering path.

SteamDrive can still launch games without a compatible artwork-rendering terminal. In that case, the cover-art preview is unavailable.

### 1. Run the installer

Connect the USB drive. Open **Windows PowerShell normally**. Administrator privileges are not required.

Copy and run:

```powershell
irm https://raw.githubusercontent.com/raiyan-510/SteamDrive/main/Setup-SteamDrive.ps1 | iex
```

The command downloads and runs the installer. When started this way, SteamDrive creates a temporary script copy so it can install the launcher as a file. That temporary copy is removed after the installation process finishes.

### 2. Select your USB drive

The installer lists eligible writable USB data volumes. Check the displayed drive letter, volume label, capacity, and disk information before selecting one.

### 3. Confirm the installation

Type:

```text
INSTALL
```

SteamDrive creates its own folder on the selected USB volume. It does not format the drive or delete unrelated files.

<div align="center">

<img src="assets/installation.png" alt="SteamDrive installer showing USB volume selection and installation" width="85%">

<sub><strong>THE INSTALLER</strong> · Select and confirm the intended USB data volume.</sub>

</div>

### 4. Test USB detection

When installation finishes, safely eject the USB drive and reconnect it. The watcher should detect the registered device and open the launcher.

## Using the launcher

SteamDrive is designed for keyboard navigation.

| Key | Action |
|:---:|---|
| `↑` / `↓` | Move through your game library |
| `Enter` | Launch the selected game through Steam |
| `R` | Refresh the discovered Steam library |
| `Q` / `Esc` | Exit SteamDrive |

The terminal must be at least **70 columns wide and 22 rows high**.

### Artwork and local cache

SteamDrive downloads game header artwork in the background, using a small pool of PowerShell runspaces. Artwork is stored locally on the current PC at:

```text
%LOCALAPPDATA%\SteamDrive\Artwork
```

This means artwork does not need to be downloaded again when it is already cached on that PC. The cache is local to the Windows user and computer, not stored on the USB drive.

<div align="center">

<img src="assets/artwork-cache-status.png" alt="SteamDrive artwork cache status showing downloaded artwork items" width="75%">

<sub><strong>BACKGROUND ARTWORK CACHE</strong> · Artwork downloads and preparation happen separately from library navigation.</sub>

</div>

## Why use SteamDrive?

**A dedicated game launcher on your USB drive.** Keep the launcher with your drive instead of looking for a separate script or shortcut on every computer.

**Less navigation.** Browse detected Steam games in one focused interface and launch the selected title with a key press.

**Automatic detection.** Reconnect the registered USB drive and the Windows watcher can open the launcher for you.

**A visual library.** Game details and cached cover artwork make the terminal interface easier to navigate.

**No unnecessary drive changes.** SteamDrive creates its own folder and does not format the USB drive or touch unrelated files.

## Troubleshooting

<details>
<summary><strong>No eligible USB volume appears</strong></summary>

- Make sure the USB data partition is mounted and writable.
- The volume must be at least 512 MB.
- EFI and system volumes are excluded. Volumes labelled `VTOYEFI`, `EFI`, or `SYSTEM` are also excluded.

</details>

<details>
<summary><strong>No games appear</strong></summary>

- Confirm Steam is installed.
- Confirm the Steam library folders are accessible.
- Make sure the games are installed on this PC. Games that only exist in your Steam account are not detected as installed games.

</details>

<details>
<summary><strong>Artwork preview is unavailable</strong></summary>

- Confirm Windows Terminal is installed and that SteamDrive detects a compatible version.
- The artwork preview requires the supported terminal rendering path.
- Internet access is required to download artwork. A downloaded cache image by itself does not guarantee that the terminal can render it.

</details>

<details>
<summary><strong>The USB reconnect does not open SteamDrive</strong></summary>

- Confirm the USB drive is the same registered device and volume used during installation.
- Confirm the SteamDrive shortcut exists in the current Windows user's Startup folder.
- Check the watcher log at `%LOCALAPPDATA%\SteamDrive\watcher.log`.
- Remember that automatic detection is configured per Windows user account.

</details>

## Uninstall

A separate uninstaller is included: `Uninstall-SteamDrive.ps1`.

Run it from Windows PowerShell as the same Windows user who installed SteamDrive:

```powershell
irm https://raw.githubusercontent.com/raiyan-510/SteamDrive/main/Uninstall-SteamDrive.ps1 | iex
```

The uninstaller detects SteamDrive startup shortcuts and connected USB installations. It lets you choose whether to:

- Remove SteamDrive startup shortcuts and stop matching watcher processes.
- Remove the `SteamUSBLauncher` folder from detected USB drives.
- Remove local artwork, logs, and application data from `%LOCALAPPDATA%\SteamDrive`.

Each cleanup category is optional, and the script requires you to type `UNINSTALL` before making changes. USB cleanup is limited to the verified `SteamUSBLauncher` folder. Steam, installed games, unrelated USB files, and unrelated startup entries are not targeted.

Only currently connected USB installations can be detected for USB-folder cleanup. Reconnect a drive before running the uninstaller if you also want its launcher folder removed.

## Project information

| | |
|---|---|
| Project | SteamDrive |
| Current script version | 1.2.4 |
| Platform | Windows |
| Runtime | Windows PowerShell 5.1+ |
| Main file | `Setup-SteamDrive.ps1` |
| Repository | [raiyan-510/SteamDrive](https://github.com/raiyan-510/SteamDrive) |

---

<div align="center">

**STEAMDRIVE**

*Your library, ready when your drive is.*

[View the repository](https://github.com/raiyan-510/SteamDrive)

</div>
