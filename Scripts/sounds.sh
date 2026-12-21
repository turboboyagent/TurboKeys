#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=references/vendor/FreePats
mkdir -p "$dest" .build/downloads
fetch_bank() {
  local file=".build/downloads/$1" hash=$2 url=$3
  if [[ ! -s "$file" ]]; then
    curl -fLSs --retry 2 -o "$file.part" "$url"
    mv "$file.part" "$file"
  fi
  printf '%s  %s\n' "$hash" "$file" | shasum -a 256 -c -
}
if [[ ! -s "$dest/Piano.sf2" || ! -s "$dest/Kick04.wav" || ! -f "$dest/.complete" ]]; then
fetch_bank piano.7z 543774e268e00eaf13968c53d9a42eada7f13564e559d51534ed552507c971ad https://github.com/freepats/fm-piano1/releases/download/2019-09-16/FM-Piano1-SF2-20190916.7z
fetch_bank kit.7z dbb2e5bb8268022fffa6dcc3d11a93368316038bf3ae81a965c58e9d490ed23b https://freepats.zenvoid.org/Percussion/SynthesizerPercussion/SynthesizerPercussion-SFZ-20220718.7z
tar -xOf .build/downloads/piano.7z '*.sf2' > "$dest/Piano.sf2"
tar -xOf .build/downloads/piano.7z '*/LICENSE.txt' > "$dest/CC0.txt"
tar -xOf .build/downloads/piano.7z '*/README.txt' > "$dest/Piano.txt"
tar -xOf .build/downloads/kit.7z '*/readme.txt' > "$dest/Percussion.txt"
for sound in Kick04 Claves01 Snare09 Clap01 OpenHiHat02-01 LowTom02-01 ClosedHiHat01-01 Cymbal02 Kick06 Snare14 ClosedHiHat02-01 MidTom02-01 HighTom02-01 Shaker04 ShakerLong01 Cymbal01-01; do
  tar -xOf .build/downloads/kit.7z "*/samples/$sound.wav" > "$dest/$sound.wav"
  test -s "$dest/$sound.wav"
done
touch "$dest/.complete"

fi
if [[ ! -f "$dest/.fischer24" ]]; then
  fetch_bank fischer.tar.gz d6957981ca0538b8db9af1e21f0a2c2a3dfe8b932360ac8ab56906a3e28079fa https://codeload.github.com/tidalcycles/sounds-tr808-fischer/tar.gz/85fbecf1bec32553395625ea659e2a56dfd7c0e1
  kit=.build/downloads/fischer.tar.gz
  for sound in BD0000 BD0075 BD2525 BD5050 BD7500 BD7575 SD0000 SD2575 SD5050 SD7575 CP CH OH00 OH75 CY2525 CY7575 LT25 MT50 HT75 CB CL MA RS LC25; do
    tar -xOf "$kit" "*/$sound.WAV" > "$dest/$sound.wav"
    test -s "$dest/$sound.wav"
  done
  tar -xOf "$kit" '*/LICENSE' > "$dest/Fischer-CC0.txt"
  tar -xOf "$kit" '*/README.md' > "$dest/Fischer-README.md"
  touch "$dest/.fischer24"
fi
