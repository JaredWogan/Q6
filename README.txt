Q6
==

One launcher for your game on PC: pick the vodka build, Larp More Better or Bogdy (VIctory Suspect, NVIDIA cards only),
manage your mods and their versions, change settings, warm up shaders, and switch save profiles.

Install
-------
1. Unzip Q6-Setup.zip anywhere.
2. Double-click "Install Q6.bat".
3. Pick where Q6 goes (for example D:\Games): a Q6 folder is made inside it. Q6 keeps everything it makes there: the builds, mods, save profiles,
   the shader cache, backups and downloads. You can move any of them later on the Q6 page.
4. Tick "Make a desktop shortcut" if you want one (you can add one later on the Q6 page too).

Running the installer again updates Q6 in place and keeps your builds, saves, settings and cache.

First start
-----------
Q6 looks for game_scarlett_master.exe by itself. If it can't find it, it asks you for the game
folder or the exe. Then pick:
  * Bring over my Ignition setup: copies vodka, your mods, keybinds and versions (Ignition keeps
    working untouched), and optionally your saves and shader cache.
  * Start fresh: Q6 downloads the build you pick and the mods.

Pages
-----
  Play      Pick vodka, Larp More Better or Bogdy and play. Shows the shader build progress and your mods.
  Mods      Versions per mod (install, update, roll back), on/off, Hold and Skip, update all, undo.
            Q6's compatibility patches are applied after every install (listed on each mod).
            "Add a mod" takes any mod's GitHub link: Q6 installs its newest release and keeps it updated.
            "Remove" takes a mod out (its files go to Backups, so it can come back).
  Settings  The build's launch settings (simple names and descriptions) and the in-game F10 settings.
            Every build shares your keys (bindings.ini), saves, in-game settings and the settings
            they have in common (console, V-Sync, DLSS preset, controller, add-ons ...): change one
            in any build and the others follow. Switching builds backs up your saves first.
  Saves     Save profiles with their slots, autosave and SixM save. Switch, make, back up, import
            (a folder or a zip), and give each profile a nickname and a note.
  Backups   Files updates replaced, removed mods and saves backups. Restore, pin or delete them,
            and set cleanup limits (how many to keep, how much space).
  Tools     Shader warm-up (Prepare for Bogdy), graphics runtimes (DLSS, Streamline, FSR, XeSS ...
            downloaded from their makers and checked, for vodka and Bogdy), NVIDIA shader heap,
            clear the shader cache, checks. Installing a build also installs the runtimes it needs.
  Q6        Game folder, where Q6 keeps things, updates, shortcuts.

Files
-----
The Q6 folder (for example D:\Games\Q6):
  Q6.lnk                  starts Q6
  LAUNCHER                Q6 itself: Q6.exe, Q6.vbs, Q6 (with console).bat, app, ui, assets, and
                          q6.json (your Q6 choices: folders, active build, preferences)
  BUILDS\vodka, BUILDS\lmb  each build with its own mods (q6-state.json has versions, holds, skips)
  SAVES                   the saves and in-game settings both builds share, the shared key bindings
                          (bindings.ini), and SAVES\Profiles: the save profiles you aren't playing now
  BACKUPS                 BACKUPS\SAVES (saves before a switch, an update or an import), BACKUPS\vodka
                          and BACKUPS\lmb (files an update replaced, removed mods). Kept to the limits
                          you set on the Backups page (how many, how big).
  LOGS                    every log: q6.log (what Q6 did), install.log (the setup), play and warm-up
                          logs, and LOGS\vodka, LOGS\lmb, LOGS\game: copies of the builds', mods' and
                          the game's own logs, made when the game closes or you open LOGS from Q6
  CACHE, TEMP             the shader cache, and downloads while Q6 works

An install from Q6 0.3 is moved into these folders by itself.

Q6 needs Windows 10 or 11 with Microsoft Edge (it draws its window with Edge) and
Windows PowerShell 5.1 (built in). It only listens on 127.0.0.1, with a new secret per start.

Fonts: Inter by The Inter Project Authors, SIL Open Font License 1.1 (ui\fonts\OFL.txt).
