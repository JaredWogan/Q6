#!/bin/bash
# builds Q6.exe, Q6-Setup.zip and Q6-Setup.exe into $1 (default /tmp/q6build)
set -e
SRC=$(cd "$(dirname "$0")" && pwd); OUT=${1:-/tmp/q6build}
W=$(mktemp -d)
dotnet build "$SRC/launcher/Q6/Q6.csproj" -c Release -o "$W/exe" -v q -nologo >/dev/null
P="$W/Q6-Setup"; mkdir -p "$P/setup/payload"
cp -r "$SRC/app" "$SRC/ui" "$SRC/assets" "$SRC/Q6.vbs" "$SRC/Q6 (with console).bat" "$SRC/README.txt" "$P/setup/payload/"
# nothing taken from the game goes out: its icon is made from the player's own game folder at run time, and
# VISE's game profiles come from vodka or VISE's own release (Sync-ViseProfiles)
rm -f "$P/setup/payload/assets/game.ico" "$P/setup/payload/app/templates/vise-profiles/1.0.2.1.json" "$P/setup/payload/app/templates/vise-profiles/natives.1.0.2.1.json"
cp "$W/exe/Q6.exe" "$W/exe/Q6.exe.config" "$P/setup/payload/"
cp "$SRC/setup/Install-Q6.ps1" "$P/setup/"; cp "$SRC/Install Q6.bat" "$SRC/README.txt" "$P/"
find "$P" -type f \( -name '*.ps1' -o -name '*.bat' -o -name '*.vbs' -o -name '*.txt' -o -name '*.html' -o -name '*.css' -o -name '*.js' \) -exec sed -i 's/\r$//; s/$/\r/' {} +
# the setup exe carries setup\ (with its payload) inside it
(cd "$P/setup/payload" && zip -qr "$SRC/launcher/Setup/payload.zip" .)
dotnet build "$SRC/launcher/Setup/Setup.csproj" -c Release -o "$W/setup" -v q -nologo >/dev/null
unzip -l "$SRC/launcher/Setup/payload.zip" | head -5
mkdir -p "$OUT"; cp "$SRC/launcher/Setup/payload.zip" "$OUT/payload-$(tr -d "\r\n" < "$SRC/app/version.txt").zip"; rm -f "$SRC/launcher/Setup/payload.zip"
cp "$W/setup/Q6-Setup.exe" "$P/"
mkdir -p "$OUT"; rm -f "$OUT/Q6-Setup.zip"
mkdir -p "$W/zip/Q6-Setup"; cp "$W/setup/Q6-Setup.exe" "$P/README.txt" "$W/zip/Q6-Setup/"
(cd "$W/zip" && zip -qr "$OUT/Q6-Setup.zip" Q6-Setup)
cp "$W/setup/Q6-Setup.exe" "$OUT/Q6-Setup.exe"
cp "$W/exe/Q6.exe" "$OUT/Q6.exe"
ls -la "$OUT"
