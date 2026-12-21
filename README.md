<img align="right" src="docs/TurboCase.png" width="116" alt="TurboCase">

# TurboCase

**Turn your Mac keyboard into a 25-key instrument and loop studio.** Play a chord with one hand, shape it with the mouse, then layer drums, bass and keys. The sounds are built in. You can play offline.

[Download the DMG for Apple Silicon](https://github.com/turboboyagent/turboboy-keys/releases/download/v0.4.1/TurboCase-0.4.1-arm64.dmg) · [Release notes and SHA-256](https://github.com/turboboyagent/turboboy-keys/releases/tag/v0.4.1) · [По-русски](README.ru.md)

![TurboCase in the Malachite and Walnut finish with the default QWERTY layout](docs/instrument.png)

## First launch

Requires **Apple Silicon and macOS 14 or later**. The disk image includes the app, all 40 percussion sounds and five playable demos. Drag TurboCase to Applications, eject the disk image and launch the app from Applications.

This release is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Review [Apple’s guidance for downloaded apps](https://support.apple.com/en-us/102445) and verify the checksum before deciding whether to open it.

The app follows the first supported language in your macOS preferences and defaults to English. Choose **TurboCase → Language → English / Русский** or open Settings with **⌘,**. The change takes effect immediately and is remembered. The letters on the keys follow the active keyboard layout independently.

## Hear it play

Press **⇧⌘D** or choose **Demos → Play All on Repeat**. Five original eight-bar tunes play in sequence. The app plays the notes and drum hits through its own instruments. Follow the moving keys and pads, or join in with your keyboard. Press **Esc** to stop.

| Tune | Tempo | Sound |
|---|---|---|
| After Hours | 96 BPM | Syncopated electric piano and bass |
| Glass Garden | 76 BPM | A bell melody over broken chords |
| Neon Run | 124 BPM | A fast bass line with an echo lead |
| Redline | 132 BPM | Eight tracks of syncopated bass, sharp chords and a pulsing arpeggio |
| Iron Tide | 94 BPM | Nine tracks with half-time drums, tom fills and a bell countermelody |

Click a title to repeat just that tune. Use **⌘L** to show the player and slow down to 75% or 50% without changing pitch. All the notes fit the default 25 keys. Demo mode leaves your project open. Choose **Demos → Open as Project** to remix a copy, mute the melody and play it yourself.

![Demo player with keyboard hints and speed controls](docs/demo-en.png)

## Play your first loop

1. Hold **Z + C + B** on a US keyboard for a C major chord. Scroll over the first knob to change brightness. Hold **⌥** for smaller steps. Double-click to reset a control.
2. Open **Recording → Tracks** with **⌘L**. Choose two bars and tap **Tap Tempo** at least four times. Set **Timing** to **Soft** and the grid to **1/4**.
3. Press **⌘R**. Count four clicks, then alternate **Space** and **F** on the beat. After eight beats, your drums start looping. Soft timing moves each hit 65% closer to the grid. Choose **As Played** from a track’s menu to undo the timing correction.
4. Choose **Round Bass**, press **⌘R** again and enter on the next loop. Switch to **FM Piano** to play over both tracks. Each track keeps its own instrument, pad assignments, level and recorded control changes.

See **Help → Playing and Recording Guide** for the full walkthrough.

<p align="center">
  <img src="docs/tracks-en.png" width="46%" alt="After Hours, with drums, bass and piano at 96 BPM">
  <img src="docs/sounds-en.png" width="46%" alt="The pad sound library with kick drum choices">
</p>

## Controls and recording

Move the pointer to the top edge of the instrument. The square **Stop** button releases notes and stops playback and recording. You can play again immediately. A speaker on a track only mutes that track. Use **×** or **⌘W** to close the instrument. If you have unsaved changes, you can save, cancel or discard them.

| Action | Shortcut or gesture |
|---|---|
| Remap any of the 25 notes, 8 pads or 10 panel actions | **⌘K** or right-click a key |
| Choose a pad sound or import WAV, AIFF or CAF | **⌘D** or **⌥**-click a pad |
| Play or stop the loop | **⌘Return** |
| Record a track or finish the current take | **⌘R** |
| Save an editable project with samples | **⌘S** for a `.tbkeys` file |
| Export one cycle of the unmuted tracks | **⌘E** |
| Start or finish a live stereo WAV | **⇧⌘R** |
| Stop all sound and recording | **Esc** |

The studio supports up to 32 tracks and 1, 2, 4 or 8 bars of 4/4. The five presets are FM Piano, Night Keys, Glass Bell, Tape Echo and Round Bass. Use **Kits → Eight Kicks** to compare bass drums across the first eight pads. Imported samples can be up to 12 seconds each. Projects hold up to 128 imported sounds totaling up to 48 MiB.

Live WAV files go to **Music / TurboCase** at 48 kHz, 16-bit stereo. They include the loop and your playing, excluding the metronome and microphone. Switching apps ends the recording. A single take can run up to four hours. Save your project separately to edit the tracks later. After an interrupted session, the app can offer a backup of completed takes.

Choose one of four finishes under **Appearance**. Drag an empty part of the panel to move the window, or use its lower-right corner to resize it.

![Ivory finish with active notes and the brightness control](docs/ivory.png)

## Build from source

Use an Apple Silicon Mac with a recent Xcode toolchain and the macOS 26 SDK or newer. The deployment target is macOS 14. Building uses Swift, C++17 and system frameworks. The first build fetches [three pinned CC0 sound archives](THIRD_PARTY.md) and checks their SHA-256 digests.

```sh
git clone https://github.com/turboboyagent/turboboy-keys.git
cd turboboy-keys
./Scripts/build.sh
./Scripts/test.sh
./Scripts/dmg.sh
```

The app and disk image appear in `build/`. Run tests in a logged-in desktop session with an audio output. The suite covers live WAV capture, offline rendering, per-track playback, timing, file validation, recovery, both languages and panel drawing. The packaging script verifies the disk image, mounts it read-only and tests the bundled sounds again. For a quick offline check of an existing build, run the following command.

```sh
"build/TurboCase.app/Contents/MacOS/TurboCase" --check-bundle
```

This version runs as a standalone instrument. External MIDI routing, plug-in hosting and Intel builds are outside its current scope.

## Developer

Find **TurboBoy** on [GitHub](https://github.com/turboboyagent) and [Twitter / X](https://x.com/turb0_boy). Both links are available in **TurboCase → Developer** and **About TurboCase**.

## License

The code and five demos are [MIT licensed](LICENSE). See [audio credits and licenses](THIRD_PARTY.md) for the bundled CC0 sounds. The screenshots are rendered from the app’s native views.
