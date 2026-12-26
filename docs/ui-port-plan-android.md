# UI port to Android: plan

## Direction

The source interface (BitchPlay/UI, 35 SwiftUI files, about 19,700 lines) is the base. Each screen is translated to Compose from the SwiftUI code, then Amber's engine and features are plugged back in: Listen Together, equaliser, multiple lyrics sources, downloads, response cache, VPN message, reachability banner, queue notices. Where the source lacks something Amber has, the screen keeps it. Podcasts and local music return as sections of Library, as on the iOS branch (feat/ios-amber: PodcastsView, LocalMusicView).

Android minSdk is 33. The desktop is being rewritten separately and is not a constraint; sharedUi may change freely.

Liquid glass keeps using Backdrop (Kyant0), already vendored in the app.

## Steps and status

| Step | Scope | Status |
| --- | --- | --- |
| 0 | CI report for Android (ci-status-android.md) | done |
| 1 | Playback indicator on artwork (PlaybackWaveform) | done, not tested on device |
| 2 | Design tokens and common components | to do |
| 3 | Now Playing, backdrop, queue, effects, canvas | partly compared: seek bar colours and touch height, and the close handle (38 x 5 dp, 70 % white, 6 dp down, 2 dp shadow) already match the source; the rest to do |
| 4 | Lyrics | to do |
| 5 | Library with Podcasts and Local music sections, downloads | to do |
| 6 | Home, Explore, Search, detail pages | to do |
| 7 | Navigation, mini player, menus, settings, Replay | to do |
| 8 | Library transfer (export and import) | to do |

## Step 1: playback indicator

| Difference | Status |
| --- | --- |
| 24 dp black plate at 52 % with 3 thick bars, only while playing | applied: the artwork is darkened at 18 % black in its own corner shape for the current track, playing or not |
| 3 bars | applied: 5 capsules, 1.75 dp wide and apart, in a 15.75 x 13 dp box |
| Bar motion | applied: height 1.75 dp + activity x envelope x (0.25 + 0.75 x wave), with the source's envelopes, phases and frequencies |
| Pause | applied: activity eases to 0 over 0.2 s, the bars fall to dots and time stops |
| Reduce animation | applied: LocalReduceAnimation (app setting or system animator scale 0) makes activity jump to its final value |
| Track-number slot | applied: waveform alone, no darkening |
| Local folder grid icon for current and paused | applied: replaced by the overlay with dots |
| Hit testing | applied: the overlay has no pointer input |

## Navigation

Amber Android keeps Podcasts as a tab in the bottom bar (decision by Kelian), so it has five tabs where the source has four. Local music stays a folder in the Library list.

## Step 3: Now Playing, queue panel

Reference: PlayerQueueView.swift and NowPlayingView.swift (bottom bar), checked against PlayerQueue.kt and PlayerControls.kt. The iOS Amber UI (PhoneApp/Amber/UI on feat/ios-amber) is identical to the source for these two files apart from a few lines.

| Difference | Status |
| --- | --- |
| Queue panel opens with a row of mode buttons (shuffle, repeat, autoplay, audio effects), 38 dp capsules, 12 dp apart, 20 dp icons; active is black at 70 % on white at 60 %, inactive white on white at 12 %; pressed scales to 0.94 over 0.22 s | applied |
| Gap between the mode row and the list is 20 dp | applied |
| Amber's "Queue" title and Clear in the panel header | applied: replaced by the mode row; Clear remains on the "Next in queue" heading, as in the source |
| Bottom bar swaps its capsule for the three modes while the queue is open | applied: output and Listen Together capsule always shown, as in the source |
| Repeat badge on the queue button when the queue is closed and repeat is on (20 dp circle, white 12 %, offset 7 / -7) | applied |
| Amber's history and "Now playing" rows, queue locking during a party, drag handling | kept: Amber only |
| Lit state of the lyrics and queue buttons: black glyph on a white 88 % disc, 40 dp | applied; replaces Amber's cut-out tile |
| "Continue Playing" heading (17 sp semibold) | applied |

## Step 6: Home shelves and cards

Reference: FeedViews.swift (ShelfView, MediaCard), checked against HomeScreen.kt (SectionHeader, Shelf, ShelfCard).

| Difference | Status |
| --- | --- |
| Shelf title 20 bold, subtitle 15 secondary 3 apart, 20 side padding, 12 to the row | applied |
| Gap between shelves 32 | applied (was 26 plus 10 of header padding) |
| Card width max(140, min(224, 40 % of the screen width)); Amber used a fixed 150 | applied on home shelves; other carousels keep 150 |
| Card spacing 12 | applied (was 14) |
| Artwork radius 5, circle for artist cards (browse id starting with UC); Amber used 12 | applied for artwork cards; Amber's service cards (downloads, local, WebDAV, SMB) keep 12 |
| Gap between artwork and title 5 (was 10) | applied |
| Card title and subtitle 13 (were 16 and 14) | applied |
| Pin icon 11 and 3 from the title | applied |
| Border 0.5 at 12 % of the primary colour; Amber's shared thumbnail border is 1 dp at 15 % | applied on home shelf cards only |
| Hero cards (3:4, 12 radius, black gradient at 68 %), 61.5 % of the width up to 340 | applied to the first home shelf, only when Top Picks (Amber only, same 3:4 cards) is not showing |
| Update banner on Home | applied; it replaces the automatic update popup, which now opens from the banner or the top bar icon |
| Support banner | not ported: it asks for donations to the source author |
| Browse Categories row on Explore | to do |
| "Show all" link on shelf headers | kept: Amber only |

| Home column rows (NewMusicSongRow): artwork 48 with radius 4 (was 7), title 16 regular, subtitle 13 with 1 between, row height 56 | applied to CompactTrackRow |
| Row options button: horizontal ellipsis, 18 | applied to RowMoreButton, so every row that uses it changes |
| Song list rows (SongRow): artwork 54 with radius 9 (52 and 8 in search), title 16 medium, artist 14, duration 12 medium, 40 x 48 menu | to do |

## Step 6: search and detail

Reference: SearchView.swift (SearchSongResultRow, browseRow, suggestions) and DetailView.swift (ReleaseDetailView.phoneReleaseHeader, ReleaseTrackRow), SongRow in FeedViews.swift.

| Difference | Status |
| --- | --- |
| List song rows (SongRow): artwork 54 with radius 9, 12 to the text, title 16 medium, duration 12 medium, no gap between title and artist | applied to the shared row |
| The current track is marked only by the artwork overlay (waveform and dimming) or the waveform in the number slot; no tinted title, no trailing icon, no tinted background | applied to the shared row; selection still tints |
| Search result rows: artwork 56 (100 wide for video) with radius 4, 12 to the text, title 16 regular, subtitle 13, 10 above and below, 20 on the left | applied to song rows, typeahead rows and browse rows (artist circle, chevron 14 at the end) |
| Search suggestion rows: minimum height 52, icon 18 then 8, text 16 | applied; the fill arrow stays |
| Album page header: sleeve 2/3 of the width with radius 7, title 21 semibold, artist 20, 4 between lines, 16 before the actions, circles 48 | applied; Amber's shadow, canvas, library toggle and download-all stay |
| Album page "immersive" header (full-bleed artwork) | already present in Amber as the full-bleed sleeve setting, canvas included |
| Tablet header: sleeve beside the credits from 600 dp of width, sleeve between 200 and 300 | applied |
| Search filter chips (selected: filled capsule in the accent colour, 15 semibold, 36 high) and dividers inset 88 | to do |
| Search category grid (two columns, 12 apart, 20 side padding) | to do |
| Detail track rows (ReleaseTrackRow) | to do |

## Step 7: mini player

Reference: MiniPlayer.phoneBody in RootView.swift, checked against MiniPlayer.kt (the floating capsule). The glass bar's docked accessory (GlassNavBar.kt) was not changed.

| Difference | Status |
| --- | --- |
| Artwork 30 with radius 5 and a hairline border, 10 before the text (Amber: 40, radius 8) | applied; the video cover is 53 wide |
| Vertical padding 4, so the bar is 48 high (Amber: 8 and 56) | applied |
| Play and pause glyph 23 in a 40 slot (Amber: 32); loading spinner scaled to match | applied |
| Title 16 semibold with -0.2 spacing, artist 13 | applied |
| Next glyph 25 squashed to 0.85, 8 after the play button; swipe of 72 or more changes track; capsule edge at 10 % white | already identical |
| Tablet mini player with the full transport row | to do |

## Step 7: settings and search filters

| Difference | Status |
| --- | --- |
| Search filters: plain text choices 16 apart, the selected one a filled capsule in the accent colour (15 semibold, 36 high, 12 side padding), hairline under the row, scrolls sideways | applied; Amber's pill segmented control is gone from search only |
| Settings rows: minimum height 44 (Amber: 52) | applied |
| Settings rows: icon 22, 14 to the text, title 17, subtitle 15 up to 5 lines | already identical |
| Settings groups follow the system form list on iOS; Amber keeps its inset cards | kept |
| Settings search field and audio effects pages | already present in Amber (SettingsSearch, equaliser screen, audio pipeline dialog) |

## Step 6: detail rows and search categories

| Difference | Status |
| --- | --- |
| Detail page track rows (ReleaseTrackRow): artwork 48 with radius 4, title 16, artist 13, row 56 high, no tint on the current track | applied to CompactSongRow; suggested rows take SongRow's values (artwork 54, radius 9, title 16 medium) |
| Album track rows with a number in an 18 wide column, 12 to the title, row 50 high, title regular | applied |
| Hiding the artist on album rows when it is the album's artist | applied; the row drops its second line |
| Search page with nothing typed shows the category grid (two columns, 12 apart, 20 side padding; cards 1.78 wide, radius 14, full-width cover, title 16 semibold at the bottom left over a black gradient at 36 %) | applied; the categories come from Explore and are loaded when Search opens |
| Explore category cards (stripe, duotone, radius 18, ratio 1.72) | already identical |

## Step 8: library transfer

Read: LibraryTransferSettingsView.swift, Models/LibraryTransfer.swift and Models/LibraryImportOperation.swift from the source, and the iOS Amber version of the same files (format name amber-library, version 1, source "amber").

Decision: Android reads and writes the same amber-library version 1 JSON as iOS Amber, so a file moves between the two. The source's catalogue tracks, albums and pins have no Android counterpart; the on-device music library (songs and collections) does not exist on Android either, where the library is the YouTube account's.

| Part | Status |
| --- | --- |
| Export: the local playlists (LocalPlaylistStore) as playlists with their tracks, plus an empty library block so the iOS reader accepts the file; tracks that are local files or add-on sources are left out | applied (Settings, Your data, Export library) |
| Import: playlists from an amber-library file; a playlist with the same name and the same tracks as an existing one is skipped; the format, version, source and size (32 MB) are checked and a bad file is refused whole | applied (Settings, Your data, Import library) |
| Account favourites, albums and pins in the file | not read or written: they live on the YouTube account on Android |
| The transfer sheet and its progress (LibraryImportOperation) | not ported: the import is quick and runs in place |

## Three song rows

SongRow (lists: history, local folders), the search result row and ReleaseTrackRow (album and playlist pages) are three different rows in the source. The shared row has one flag for each of the last two. An earlier commit had given album, playlist, history and local folder rows the search result sizes, and had not set the 13 point subtitle on search rows; both are fixed.

## Player backdrop

The flat backdrop's gradient (black 6 % to 30 %) and the Replay card's (18, 30, 55 %) match the source. The colour field, the mesh and the artwork blur have not been compared.

## Step 7: song menu and Replay stories

| Difference | Status |
| --- | --- |
| Song menu: "Play next" before "Start radio" | applied |
| Story backgrounds: one colour per chapter fading to black from the top right, the artwork colours over it at 80 % | applied to Amber's eight pages |
| The source's quiz and soundtrack chapters | not ported: they are features, and Amber's pages (genres, habits, sharing) differ; to decide |
| Bottom navigation bar and long-press menus | the source uses the system ones; Amber's own versions are kept |

## iOS Amber 1.0.30 to 1.0.38 (up to 86a47154)

| Change on iOS | Android |
| --- | --- |
| Replay moves from the top to the bottom of Home | applied: the Replay cards close the Home feed, once no further page is loading |
| Podcasts show public shelves when signed out | to do (needs a new fetch) |
| Settings and library transfer open full screen | to check |
| Queue history becomes optional, off by default; option to hide the status bar in the player | not ported: Android keeps its history; to decide |
| Discord removed | applied to the Android app (decision by Kelian): presence, sign-in, settings page, strings and the community link; the stored token is erased at next start. The shared gateway code stays because the desktop uses it |
| Live Activity, Siri, iPhone import, widget | iOS only |
| Last.fm scrobbling, cache limit, silence skipping, normalisation, data saver, vocal removal, Automix | engine work on iOS; Android already has these settings or the engine they come from, not checked one by one |

## iOS Amber 1.0.39 to 1.0.45 (up to 99643505)

| Change on iOS | Android |
| --- | --- |
| Queue panel: the fourth button is Automix (on or off) instead of Audio | applied; the audio pipeline stays reachable from the quality label |
| Current lyric line above the progress bar, off by default | applied (Settings, Lyrics on player) |
| Lyric sharing, translation, music videos, Spotify canvas, artist signatures, queue history, hide status, legacy mesh, data saver, Atmos, export of downloads, Replay genres | already in Android |
| Sound mode (transparent, enhanced, clarity, reference), per album loudness, mix on skip, smart sequencing, phrase length | not ported: no Android engine setting for them |
| Automix transition effects and loop bridge (native-core) | not ported: Android does not use native-core; its Automix is its own Kotlin code |
| Live Activity, widget button, iPhone and Apple Music import, crash report | iOS only |

