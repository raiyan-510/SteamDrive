# SteamDrive

**Turn a selected USB drive into a portable, keyboard-controlled Steam game launcher.**

SteamDrive is a single-file Windows PowerShell launcher. It discovers games installed through Steam, displays a terminal-based library, downloads cover artwork in the background, and can automatically open when its registered USB drive is connected.

## Requirements

- Windows 10 or newer.
- Windows PowerShell **5.1 or newer**.
- Steam installed on the PC, with its library folders accessible.
- A writable USB data volume.
- Internet access for downloading game artwork.
- Windows Terminal 1.22 or newer for the artwork-rendering path currently detected by SteamDrive. Without a detected compatible terminal, the launcher can still run, but artwork previews are unavailable.

SteamDrive does not install Steam or copy game files to the USB. Games must already be installed on the computer running the launcher.

## Install

Open **Windows PowerShell normally, without Run as administrator**, and run:

```powershell
irm https://raw.githubusercontent.com/raiyan-510/SteamDrive/main/Setup-SteamDrive.ps1 | iex
```

Administrator privileges are not required. SteamDrive installs files only in its own folder on the selected USB volume and creates its startup shortcut in the current Windows user's Startup folder.

If PowerShell reports that script execution is disabled, run the following command in a normal Windows PowerShell window, confirm with `Y` if prompted, and then run the SteamDrive install command again:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

This sets the policy for your Windows user account only; it does not require administrator privileges or change the policy for other users. `RemoteSigned` allows local scripts to run and requires downloaded scripts to be signed or explicitly unblocked. If `MachinePolicy` or `UserPolicy` is enforced by an organization, that policy may override this setting.

The installer detects that it was launched from memory, downloads a temporary script copy, and runs that copy as a file. This gives it the script path required to install itself onto the selected USB drive. The temporary copy is removed after installation completes.

During installation:

1. Select the intended USB **data volume** from the eligible writable USB volumes.
2. Check the displayed drive letter, label, capacity, and disk information.
3. Type `INSTALL` to confirm.

SteamDrive creates its own `SteamUSBLauncher` folder on the selected volume. It does not format or repartition the USB drive, and it does not delete unrelated files.

## What installation configures

- Copies the PowerShell launcher onto the selected USB drive.
- Writes a device marker used to identify that specific USB volume.
- Creates a Windows Startup shortcut for a background USB-insertion watcher.
- Starts the watcher immediately.
- Keeps watcher logs under `%LOCALAPPDATA%\\SteamDrive\\watcher.log`.

After installation, safely eject and reconnect the USB drive to test automatic detection. The watcher checks for the registered USB and opens the launcher when it is detected. The watcher runs on that Windows user account; installation must be repeated on another PC if automatic startup detection is wanted there.

## Launcher features

- Discovers installed Steam games from Steam library folders and `appmanifest_*.acf` files.
- Shows a two-panel terminal interface: **YOUR LIBRARY** and **GAME DETAILS**.
- Displays each selected game's name, App ID, library path, and cover artwork when supported.
- Downloads artwork and converts it in background PowerShell runspaces.
- Stores artwork in the local Windows cache at `%LOCALAPPDATA%\\SteamDrive\\Artwork`.
- Refreshes the discovered library without restarting the launcher.
- Launches the selected game through Steam.

### Keyboard controls

| Key | Action |
|---|---|
| `↑` / `↓` | Navigate the game library |
| `Enter` | Launch the selected game |
| `R` | Refresh the Steam library |
| `Q` / `Esc` | Exit |

The terminal must be at least **70 columns by 22 rows**. Artwork rendering additionally depends on the terminal capability detected by the current release.

## Screenshots

### SteamDrive in action

**Forza Horizon 5**

![SteamDrive displaying Forza Horizon 5 with its cover artwork](assets/forza-horizon-5.png)

**Euro Truck Simulator 2**

![SteamDrive displaying Euro Truck Simulator 2 with its cover artwork](assets/euro-truck-simulator-2.png)

### Installation

![SteamDrive USB installer showing the selected USB volume and successful installation](assets/installation.png)

### Interface details

<p align="center">
  <img src="assets/library-panel.png" alt="SteamDrive game library panel" width="48%">
  <img src="assets/game-details-ets2.png" alt="SteamDrive Euro Truck Simulator 2 game details and cover artwork" width="48%">
</p>

![SteamDrive artwork cache status showing all eight artwork items ready](assets/artwork-cache-status.png)

## USB and data safety

- SteamDrive writes its launcher and marker only inside its own folder on the selected USB volume.
- It does not format, repartition, or erase the USB drive.
- It does not move or copy installed Steam games.
- Game discovery and artwork caching happen separately on each PC.
- The startup watcher is configured per Windows user account and is not stored as a portable background service on the USB.

## Troubleshooting

**No eligible USB volume appears**
- Make sure the USB data partition is mounted, writable, and at least 512 MB.
- EFI/system volumes and volumes labelled `VTOYEFI`, `EFI`, or `SYSTEM` are excluded.

**No games appear**
- Confirm Steam is installed and has accessible library folders.
- Confirm the games are installed, not merely present in the Steam account.

**Artwork preview is unavailable**
- Confirm Windows Terminal is installed and the current release detects a compatible version.
- Artwork download requires internet access. A successful cache download alone does not prove the terminal can render the preview.

**Automatic launch does not happen**
- Confirm the Windows Startup shortcut exists.
- Check `%LOCALAPPDATA%\\SteamDrive\\watcher.log`.
- Confirm the connected USB is the same registered device and volume used during installation.

## Uninstall

1. Remove the `SteamDrive-XXXXXXXX.lnk` shortcut from the current Windows user's Startup folder.
2. Stop the background watcher PowerShell process for this installation.
3. Delete the `SteamUSBLauncher` folder from the USB volume.
4. Optionally remove `%LOCALAPPDATA%\\SteamDrive` to clear the local artwork cache and logs.

Do not delete unrelated files or partitions from the USB drive.

## Project

- Repository: https://github.com/raiyan-510/SteamDrive
- Installer and launcher: `Setup-SteamDrive.ps1`
