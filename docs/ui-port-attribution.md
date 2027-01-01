# UI port: source and attribution

Source repository: https://github.com/P4mui/BitchPlay_iOS_Source
Commit examined: 5e8ec02cc376a461db1cdcb0d0986bf61161c008 (2026-12-17, "Update README with credits to BitChord")

## What the source says about itself

- NOTICE: an adaptation of BitChord for iPhone and iPad; the original project is distributed under the GNU GPL version 3 (LICENSE, 674 lines, GPL-3 text).
- Third-party components keep their own licenses, listed in NOTICE: InnerTubeX (AudioCore/LICENSE.InnerTubeX), the Gradle wrapper (Apache 2.0), Material Icons Rounded (BitchPlay/Resources/MaterialIcons-LICENSE.txt, Apache 2.0), sabr-rs (SabrBridge/vendor/sabr-rs/LICENSE).
- BitchPlay/Resources/AndroidLibraryIcons-NOTICE.md states that several icons reproduce Rounded Material icon paths and vector paths from BitChord's own Android icon file. The SwiftUI interface is therefore itself a rewrite of BitChord's Android Compose interface.
- The Swift files carry no per-file copyright header, so attribution is made at repository level (NOTICE and README of the source).

## Compatibility

Amber is GPL-3 (LICENSE at the root). GPL-3 code may be adapted into a GPL-3 project. Apache-2.0 material (Material Icons Rounded) may be used in a GPL-3 project provided its notice is kept.

## Rules followed for anything taken from the source

- Keep the source's notices; credit the author of the fork and the upstream project in the README credits and in NOTICE.
- No asset (icon, image, font, logo, brand name) is copied without checking its license first.
- The source's brand names do not appear in the app.
- Only the interface is considered. The audio engine, the Kotlin audio core, the Rust bridge and the network layer of the source are not used.

## Files taken from the source

Taken so far: see the table below.

| Source file | Source commit | License | Amber file | Changes |
| --- | --- | --- | --- | --- |
| BitchPlay/UI/PlaybackWaveform.swift | 5e8ec02cc376a461db1cdcb0d0986bf61161c008 | GPL-3 | sharedUi/.../components/Common.kt (PlaybackWaveform, PlaybackArtworkOverlay) | Translated from SwiftUI to Compose; the overlay shows on the current track whether or not it plays, with the bars dropping to dots on pause |
