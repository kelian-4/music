# UI port to Android: audit

Status: audit only. No source code has been ported.

## Finding that shapes the work

The source interface (about 19,700 lines of SwiftUI in BitchPlay/UI, 35 files) is a rewrite of BitChord's Android Compose interface, as its own icon notice says. Amber Android descends from the same Compose interface and already has about 29,000 lines of it in sharedUi (shared with the desktop app) and app. Most source screens therefore already have an Amber counterpart. Translating SwiftUI back into Compose file by file would duplicate existing screens and would change the desktop app, which compiles sharedUi.

## Counterparts (matched by name and role; not compared visually)

| Source (BitchPlay/UI) | Lines | Amber Android counterpart |
| --- | --- | --- |
| RootView | 1665 | app: MainActivity, AndroidAppUiHost, navigation/, GlassNavBar, FloatingBottomBar, MiniPlayer |
| NowPlayingView | 1992 | sharedUi: player/NowPlayingScreen (4248), PlayerControls (1979), PlayerDrawer |
| TabletLyricsView, TimedLyricText, SweptLyricText, LyricRowMotion, LyricsLoadingView | 1565 + 367 + 695 + 71 + 38 | sharedUi: player/PlayerLyrics (3282), LyricClock |
| LyricsOffsetSheet | 53 | sharedUi: player/LyricsOffsetSheet |
| LyricsProviderSheet, LyricsSourcesSettingsView | 82 + 69 | app: components/LyricsSourcesDialog |
| PlayerBackdrop, ArtworkBlur | 501 + 301 | sharedUi: player/ArtworkMeshBackdrop, MeshGradient, theme/ArtworkPalette |
| CanvasView | 371 | app: player/CanvasArtworkPlayer |
| PlayerQueueView | 192 | sharedUi: player/PlayerQueue (825) |
| PlayerMarqueeText | 70 | sharedUi: player/PlayerControls |
| ReplayView | 1249 | app: replay/*; sharedUi: replay/ReplayCard |
| SettingsView | 1310 | app: screens/SettingsSheet |
| DetailView, CatalogueArtistView | 1284 + 584 | app: screens/DetailScreen |
| LibraryView, MusicLibraryView | 902 + 2062 | sharedUi: screens/LibraryScreen; app: LibraryPhoneParts, LocalFolder |
| FeedViews, CatalogueShelfView | 882 + 139 | sharedUi: screens/HomeScreen, TopPicksShelf, ExploreScreen |
| SearchView, NativeSearchBar | 594 + 167 | sharedUi: screens/SearchScreen |
| SongOptionsDrawer, NativeContextMenu | 799 + 540 | app: components/SongActionsMenu, BrowseActionsMenu, IosMenu, HeldContextMenu |
| PlaylistMusicPicker, MusicPlaylistEditor | 379 + 211 | app: components/PlaylistPickerSheet, ReorderPlaylistPage |
| MusicHapticsView | 66 | sharedUi: haptics/Haptics.android |

## No counterpart found by name (to confirm by reading the code)

- LibraryTransferSettingsView with Models/LibraryTransfer and LibraryImportOperation (library export and import). Searching Amber Android for the same words gives no result.
- PlayerEffectsSheet (111 lines) and PlaybackWaveform (48 lines). Amber has EqualizerScreen, AudioPipelineDialog and AudioOutputSheet; whether they cover the same ground has not been checked.

## What is not known

- What the two apps look like next to each other. The audit compares file names and roles, not rendering. Design values extracted from NowPlayingView and NowPlayingScreen use different idioms and do not settle it.
- Which differences the user wants. A faithful port needs screenshots of the source app and of Amber Android on the same screens.

## Proposed order once the target is known

1. Design values that differ (font sizes, corner radii, spacing, opacities, materials), applied in the theme and common components.
2. Screens one at a time, starting with Now Playing, then Library, then Home. sharedUi is also built by the desktop app: every change there is checked on the desktop CI as well.
3. The features without a counterpart, if the user wants them.
