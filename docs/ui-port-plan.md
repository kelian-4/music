# Plan de portage de l'UI iOS

Branche de travail : `feat/ios-amber` (tête au moment de l'audit : `5cd5de6bb3c155644ba9c308dbf0afb36cf510dd`).
Source : `P4mui/BitchPlay_iOS_Source`, commit `5e8ec02cc376a461db1cdcb0d0986bf61161c008`.

## Licences

- Source : GPL-3 (`LICENSE`), `NOTICE` renvoyant vers le projet amont (GPL-3). Amber : GPL-3. Compatible.
- Aucun fichier Swift de la source n'a d'en-tête de copyright : l'attribution se fait au niveau du dépôt.
- Icônes `Android*` : Material Icons Rounded, Apache-2.0 (compatible GPL-3), texte conservé dans `MaterialIcons-LICENSE.txt`.
- `AndroidGridView`, `AndroidListView`, `AndroidShuffle` : tracés issus du projet amont (GPL).
- Sans licence indiquée, NON repris : `AppIcon`, `ReplayAppIcon`, `BrandMark`, `Tab*`, `Player*`, `Audio*`.
- Polices : système iOS uniquement.

## Écarts

- iOS minimum : source 26.0, Amber 18.0. API iOS 26 de la source : `glassEffect`, `buttonStyle(.glass)`, `tabViewBottomAccessory`, `tabBarMinimizeBehavior`, `ToolbarSpacer`, `navigationTransition`, `matchedTransitionSource`. Tout derrière `#available(iOS 26, *)` avec repli.
- Modèles : source `PlayerModel`, `MusicLibrary`, `QueueCoordinator` ; Amber `PlaybackController`, `PageRequests`, `DownloadStore`, `QueueEntry`, `LocalLibrary`. Une couche d'adaptation par écran.
- Branding à remplacer : textes de `SettingsView`, `FeedViews`, `MusicLibraryView`.
- Hors périmètre : `AudioCore`, `SabrBridge`, `Network`, `Playback`.

## Correspondance des écrans

| Source | Amber |
| --- | --- |
| `RootView` | `App`, `UI/RootView` |
| `FeedViews` | `UI/FeedViews`, `UI/Library/HomeView`, `ExploreView` |
| `SearchView`, `NativeSearchBar` | `UI/SearchView` |
| `LibraryView`, `MusicLibraryView` | `UI/Library/*` |
| `DetailView`, `CatalogueArtistView`, `CatalogueShelfView` | `UI/DetailView` |
| `NowPlayingView`, `PlayerBackdrop`, `ArtworkBlur` | `UI/NowPlaying/*` |
| `PlayerQueueView` | `UI/NowPlaying/UpNextPane` |
| `SongOptionsDrawer` | `UI/ActionMenus` |
| `SettingsView` | `UI/Settings/*` |
| paroles (`TimedLyricText`, `LyricRowMotion`, `SweptLyricText`) | `UI/NowPlaying/LyricsRows`, `LyricsPane` |

## Ordre

1. Socle : `Theme`, typographie, cartes, boutons, matériaux, avec repli iOS 18.
2. Navigation et mini-lecteur.
3. Accueil et explorer.
4. Recherche.
5. Pages détail.
6. Bibliothèque et téléchargements.
7. Lecteur plein écran et file.
8. Réglages.
9. Finition : chaînes (catalogue par modification de texte), accessibilité, clair/sombre, iPad, `docs/ui-port-attribution.md`, README et `NOTICE`.

## Risques

- Mémoire : lecteur plein écran (130 vers 400 Mo) et bibliothèque (1,3 Go). Les flous et fonds animés de la source peuvent aggraver ; mesurer avant/après.
- Régressions à surveiller : `showsLoading`, `YouTubeReachability`, `PlaybackFailure`, toasts, regroupement `ArtistName`, `ResponseCache`.
- Pas de Xcode ici : chaque lot coûte un run CI d'environ 30 à 35 minutes.
- Fichiers de 1 000 à 2 000 lignes : portage par morceaux.
