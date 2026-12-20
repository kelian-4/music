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
| 3 | Now Playing, backdrop, queue, effects, canvas | read; seek bar already matches the source (same Compose ancestry), remaining diffs to do |
| 4 | Lyrics | to do |
| 5 | Library with Podcasts and Local music sections, downloads | Podcasts moved from a tab to a Library section (route AppRoute.Podcasts); Local music already a section; rest to do |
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

The source tab bar has four tabs: Home, New, Library, Search. Amber Android now has the same four; Podcasts is a folder in the Library list, above Local Music, opening the account's podcasts grid on its own page. The "Podcasts" shelf is hidden from the Library page itself so it does not appear twice.
