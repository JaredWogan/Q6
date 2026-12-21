<p align="center">
  <img src="assets/q6-256.png" width="128" alt="Q6 logo">
</p>

<h1 align="center">Q6</h1>

<p align="center">
  <b>An unofficial, community-made launcher and mod manager for Windows.</b><br>
  Pick a community build, keep your mods up to date, change settings, and manage your saves, all from one window.
</p>

<p align="center">
  <img alt="Windows 10/11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4">
  <img alt="Unofficial" src="https://img.shields.io/badge/project-unofficial-lightgrey">
  <img alt="No game files" src="https://img.shields.io/badge/game%20files-not%20included-critical">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-green">
</p>

> [!IMPORTANT]
> **Q6 is only a launcher.** This repository contains **no game files, no game assets, no game code, and nothing extracted or copied from any game**. It does not include, download, unlock or crack any game, and it does not bypass any copy protection or DRM. To use it you need your own legally obtained copy of the game, already installed. Q6 is an unofficial fan project and is not affiliated with, endorsed by, sponsored by or approved by any game developer, publisher or platform holder. See [Legal](#legal) for the full notice.

---

## What it does

- **Builds:** install, update and switch between the community builds it supports (currently *vodka*, *Larp More Better* and *Bogdy*). Each build keeps its own mods, so switching is one click.
- **Mods:** install, update, roll back, hold or skip versions of each mod, turn mods on and off, and undo the last update. Add any other mod by pasting its GitHub link: Q6 installs its newest release and keeps it updated.
- **Compatibility patches:** small fixes Q6 applies after every mod install, so popular mods work together (for example, key binds that clash). Each mod shows which patches it has.
- **Settings:** every launch setting of the active build with plain names and short descriptions, plus the in-game settings. Both builds share your key bindings, saves and the settings they have in common.
- **Saves:** save profiles with their slots. Switch, create, back up, import from a folder or zip, and give each profile a nickname and a note. Your saves are backed up before every switch, update and import.
- **Backups:** every file an update replaced, every removed mod and every saves backup, with restore, pin, delete and size limits.
- **Playtime:** a running total of your game time, shown beside Play (imports Ignition's total once).
- **Discord status:** optional Rich Presence that shows "Playing Q6 Launcher" with a timer.
- **Tools:** shader warm-up, graphics runtime downloads and checks, shader cache clean-up and other checks.
- **Moving from Ignition:** Q6 can bring over an existing Ignition setup (builds, mods, key binds, saves and shader cache) without changing it.

## Requirements

- Windows 10 or 11, 64-bit.
- Microsoft Edge (Q6 draws its window with it) and Windows PowerShell 5.1. Both come with Windows.
- **Your own legally obtained copy of the game, already installed.** Q6 never provides it.

## Getting started

> Releases are not published yet. Until then you can [build Q6 from source](#building-from-source).

1. Download `Q6-Setup.zip` from the [Releases](../../releases) page and unzip it.
2. Run `Q6-Setup.exe` and pick a folder. Q6 makes its own `Q6` folder inside it and keeps everything it creates there (builds, mods, save profiles, shader cache, backups, downloads and logs).
3. Start Q6. It looks for your installed game by itself; if it can't find it, it asks you for the game's folder.
4. Choose **Bring over my Ignition setup** or **Start fresh**, pick a build, and press **Play**.

Running the setup again updates Q6 in place and keeps your builds, saves, settings and cache.

## How it works

Q6 is a small local web app:

- `app/` is the back end, written in Windows PowerShell. It runs a tiny HTTP server that listens **only on `127.0.0.1`**, with a new random secret each time it starts.
- `ui/` is the front end (plain HTML, CSS and JavaScript), shown in an Edge app window.
- `launcher/Q6` is `Q6.exe`, a small C# program that starts the back end without a console window.
- `launcher/Setup` is `Q6-Setup.exe`, the installer. It carries the app inside it and installs or updates it.
- `setup/` holds the script-based installer (`Install Q6.bat`) that does the same job without the exe.

Builds and mods are downloaded **at your request** from their authors' own releases. Q6 does not host, mirror or redistribute them. It has no telemetry and no accounts. The only network requests it makes are to check for and download releases of Q6 and of the builds and mods you use (from GitHub, or the build's own release server), and graphics runtimes from their makers' official package feeds. Every runtime download is checked against a known hash. The optional Discord status talks only to the Discord app on your own PC, and shows only that you're using Q6.

### Project layout

```
app/                  PowerShell back end (Q6.ps1 is the entry point)
app/templates/        settings layouts and default settings
assets/               Q6's own logo and icons
ui/                   the window: index.html, q6.js, q6.css, Inter fonts
launcher/Q6/          Q6.exe (C#, .NET Framework 4.x)
launcher/Setup/       Q6-Setup.exe (C#, .NET Framework 4.x)
setup/                script installer used by "Install Q6.bat"
build.sh              builds Q6.exe, Q6-Setup.exe and Q6-Setup.zip
```

## Building from source

You need the [.NET SDK](https://dotnet.microsoft.com/download) (6 or newer), `zip` and `bash` (Linux, macOS, or WSL / Git Bash on Windows).

```bash
git clone https://github.com/JaredWogan/Q6.git
cd Q6
./build.sh out
```

`out/` then holds `Q6.exe`, `Q6-Setup.exe`, `Q6-Setup.zip` and `payload-<version>.zip`.

To run Q6 straight from the source tree on Windows without building, open PowerShell in the repository folder and run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\app\Q6.ps1
```

## Help

- **Q6 can't find the game:** on the Q6 page, set the game folder by hand (the folder that has the game's `.exe`).
- **Something went wrong:** every log is in the `LOGS` folder inside your Q6 folder. `q6.log` says what Q6 did. Please attach it when you open an [issue](../../issues).
- **A mod stopped working after an update:** on the Mods page, use **Undo last update**, or pick the earlier version in the mod's version list and tick **Hold**.

## Contributing

Issues and pull requests are welcome. Please **do not** attach, commit or link game files, extracted game assets, game executables, or anything else you don't have the right to share. Pull requests that include such material will be closed.

## Credits

Q6 only installs and manages other people's work. All credit for it goes to their authors:

- **vodka** by [skuza-oss](https://github.com/skuza-oss/vodka)
- **Larp More Better** by [larp-more-better](https://github.com/larp-more-better/larp-more-better)
- **Bogdy** by [victory-bogdy](https://git.victorybogdy.com/victory-bogdy/victory-suspect)
- **VISE** (mod loader) by [letilav0](https://github.com/letilav0/VISE)
- **Kerosene** by [ACDevkit](https://github.com/ACDevkit/Kerosene)
- **Menyoo** port by [joeplenty](https://github.com/joeplenty/menyoo-dx12)
- **SixM** by [traidy2222](https://github.com/traidy2222/sixm)
- **Variable Weather Everywhere** by [Adstar123](https://github.com/Adstar123/VarIable-Weather-Everywhere)
- **SumoNoir Achievements** by [Sumo1433](https://github.com/Sumo1433/SumoNoir-Achievements)
- **PandaMart** by [Leering](https://github.com/Leering/PandaMart) (Q6 installs [a fork](https://github.com/JaredWogan/PandaMart-FixedBuckMe) with a BuckMe fix)
- **Emotes** mod by [skicarver522](https://github.com/skicarver522)
- **Custom Radio** fork by [JaredWogan](https://github.com/JaredWogan)
- **Ignition** by [femurfracture](https://github.com/femurfracture/Ignition), which inspired Q6 and whose setup Q6 can import
- **Inter** typeface by The Inter Project Authors ([rsms/inter](https://github.com/rsms/inter)), SIL Open Font License 1.1

Q6 itself is made by [JaredWogan](https://github.com/JaredWogan).

## Legal

**Q6 is an unofficial fan project.** It is not affiliated with, endorsed by, sponsored by or approved by any game developer or publisher, any platform holder, or the authors of the builds and mods it can install. All trademarks, product names and logos belong to their respective owners and are used here, if at all, only to describe compatibility.

**No game content.** This repository and every Q6 release contain only original code written for Q6, Q6's own logo and icons, and the Inter font under its open license. They contain **no** game files, executables, assets, audio, video, images, text, or data copied or extracted from any game, and no part of any game's code.

**Bring your own game.** Q6 does not provide, download, unlock or crack any game or paid content, and it does not circumvent, disable or bypass any copy protection, DRM or anti-cheat system. You need your own legally obtained copy of the game, installed on your own PC. Q6 only reads that installation to find it and to start it.

**Third-party software.** Builds and mods that Q6 can install are separate projects by other authors, downloaded at your request directly from their own public releases. Q6 does not host or redistribute them. Each is covered by its own license and terms, and you are responsible for following them and the game's own terms of use. Use mods at your own risk, and only offline or where they are permitted.

**No warranty.** Q6 is provided "as is", without warranty of any kind. Back up your saves; the authors are not responsible for any loss of data, damage, or account action.

**Takedown and contact.** If you are a rights holder and believe something in this repository infringes your rights, please [open an issue](../../issues) or contact the maintainer through GitHub, identifying the specific file. It will be reviewed and removed promptly if appropriate.

## License

Q6's own code is released under the [MIT License](LICENSE). This does not cover the Inter fonts in `ui/fonts/` (SIL Open Font License 1.1, see `ui/fonts/OFL.txt`), any game, or any third-party build or mod that Q6 installs, each of which has its own license.
