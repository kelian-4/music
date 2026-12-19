import SwiftUI

struct LyricsSourcesSettingsView: View {
  @Environment(AppModel.self) private var app
  private var order: [LyricsSource] {
    LyricsSource.ordered(app.settings.lyricsSourceOrder, enabled: nil)
  }
  private var enabled: Set<String> {
    Set(app.settings.lyricsSources ?? LyricsSource.allCases.map(\.rawValue))
  }
  var body: some View {
    List {
      Section {
        Toggle(
          "Prefer syllable sync",
          isOn: Binding(
            get: { app.settings.prioritizeSyllableLyrics ?? false },
            set: {
              app.settings.prioritizeSyllableLyrics = $0
              app.save()
            }))
      } footer: {
        Text(
          "Keep looking for word and syllable timings when a higher-priority source only has whole-line timings."
        )
      }
      Section {
        ForEach(order) { source in
          Toggle(
            isOn: Binding(
              get: { enabled.contains(source.rawValue) },
              set: { value in
                var selected = enabled
                if value {
                  selected.insert(source.rawValue)
                } else {
                  selected.remove(source.rawValue)
                }
                app.settings.lyricsSources = LyricsSource.allCases.map(\.rawValue).filter {
                  selected.contains($0)
                }
                app.save()
              })
          ) {
            Text(source.label).font(.amber(size: 16))
          }
        }.onMove { indices, destination in
          var changed = order
          changed.move(fromOffsets: indices, toOffset: destination)
          app.settings.lyricsSourceOrder = changed.map(\.rawValue)
          app.save()
        }
      } header: {
        Text("Sources in priority order")
      } footer: {
        Text(
          "Enabled sources run in parallel. Priority decides which answer is used. Genius is only fetched when a fallback is still needed."
        )
      }
      Section {
        Button("Restore defaults") {
          app.settings.resetLyricsSources()
          app.save()
        }
      }
    }.navigationTitle("Lyrics sources").navigationBarTitleDisplayMode(.inline)
      .toolbar { EditButton() }
  }
}
