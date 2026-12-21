#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
name="Turboboy Keys"
app="build/$name.app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
output="$PWD/build/${name// /-}-$version-arm64.dmg"
stage="$(mktemp -d .build/disk.XXXXXX)"
mkdir "$stage/volume"
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/TurboboyKeys" --check-bundle
ditto --noextattr --norsrc "$app" "$stage/volume/$name.app"
ln -s /Applications "$stage/volume/Applications"
cat > "$stage/volume/Start Here · Установка.txt" <<TXT
$name  ·  $version  ·  Apple Silicon  ·  macOS 14+

Перетащи $name в Applications, затем извлеки образ и открой приложение из «Программ».
Эта сборка подписана локально (ad hoc) и не проходила нотариальную проверку Apple.

Попробуй аккорд Z + C + B. Нажми пробел для бочки.
Нажми ⇧⌘D, чтобы прослушать три мелодии по кругу. Esc останавливает демо.
⌘L открывает дорожки, ⌘D — звуки пэдов, ⌘K — настройки.
Язык можно изменить в настройках (⌘,) или через меню приложения «Язык».
Смотри «Справка → Инструкция по игре и записи».

Drag $name into Applications. Eject this volume and launch from Applications.
This build is ad hoc signed and has not been notarized by Apple.

Try Z + C + B for a chord and Space for a kick.
Press ⇧⌘D to play all three demos on repeat. Press Esc to stop.
⌘L opens Tracks, ⌘D opens Pad Sounds and ⌘K opens Settings.
Choose English or Русский from $name → Language or Settings (⌘,).
See Help → Playing and Recording Guide for more.
TXT
hdiutil create -quiet -volname "$name" -fs HFS+ -format UDZO -imagekey zlib-level=9 -srcfolder "$stage/volume" "$stage/validated.dmg"
hdiutil verify -quiet "$stage/validated.dmg"
hdiutil attach -plist -readonly -nobrowse "$stage/validated.dmg" > "$stage/mount.plist"
for index in 0 1 2 3 4 5; do
    if point="$(plutil -extract "system-entities.$index.mount-point" raw "$stage/mount.plist" 2>/dev/null)"; then break; fi
done
[[ "$point" == /Volumes/* && -d "$point" ]]
trap 'hdiutil detach -quiet "$point"' EXIT
mounted="$point/$name.app"
test "$(readlink "$point/Applications")" = /Applications
codesign --verify --deep --strict "$mounted"
diff -qr "$app" "$mounted"
"$mounted/Contents/MacOS/TurboboyKeys" --check-bundle
hdiutil detach -quiet "$point"
trap - EXIT
mv "$stage/validated.dmg" "$output"
cd build
shasum -a 256 "$(basename "$output")" | tee "$(basename "$output").sha256"
