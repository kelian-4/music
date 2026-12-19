import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AmberActivitiesBundle: WidgetBundle {
  var body: some Widget {
    LyricsLiveActivity()
    DownloadsLiveActivity()
  }
}

struct LyricsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 6) {
        Text(context.state.line.isEmpty ? "♪" : context.state.line)
          .font(.headline).lineLimit(2)
        if !context.state.nextLine.isEmpty {
          Text(context.state.nextLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        HStack(spacing: 6) {
          Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill").font(.caption)
          Text(context.state.title + " · " + context.state.artist).font(.caption).lineLimit(1)
        }.foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .glassEffect(.regular, in: .rect(cornerRadius: 26))
      .padding(4)
      .activityBackgroundTint(.clear)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.line.isEmpty ? "♪" : context.state.line).font(.headline).lineLimit(2)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text(context.state.title + " · " + context.state.artist).font(.caption).lineLimit(1)
        }
      } compactLeading: {
        Image(systemName: "music.note")
      } compactTrailing: {
        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
      } minimal: {
        Image(systemName: "music.note")
      }
    }
  }
}

struct DownloadsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DownloadsActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
          if context.state.finished {
            Text("Downloads finished").font(.headline)
          } else {
            Text("Downloading").font(.headline)
          }
          Spacer()
          Text("\(context.state.completed) of \(context.state.total)").font(.subheadline).foregroundStyle(.secondary)
        }
        ProgressView(value: context.state.fraction)
        if !context.state.current.isEmpty && !context.state.finished {
          Text(context.state.current).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      .padding(16)
      .glassEffect(.regular, in: .rect(cornerRadius: 26))
      .padding(4)
      .activityBackgroundTint(.clear)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(context.state.completed) of \(context.state.total)").font(.caption)
        }
        DynamicIslandExpandedRegion(.bottom) {
          ProgressView(value: context.state.fraction)
        }
      } compactLeading: {
        Image(systemName: "arrow.down.circle")
      } compactTrailing: {
        Text("\(Int(context.state.fraction * 100))%").font(.caption2)
      } minimal: {
        Image(systemName: "arrow.down.circle")
      }
    }
  }
}
