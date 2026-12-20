import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AmberActivitiesBundle: WidgetBundle {
  var body: some Widget {
    LyricsLiveActivity()
    DownloadsLiveActivity()
    AmberMediaWidget()
  }
}

private struct MiniPlayer: View {
  let state: LyricsActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
          .font(.subheadline)
          .frame(width: 20)
        VStack(alignment: .leading, spacing: 0) {
          Text(state.title).font(.subheadline.weight(.semibold)).lineLimit(1)
          Text(state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      if let start = state.progressStart, let end = state.progressEnd, end > start {
        ProgressView(timerInterval: start...end, countsDown: false) {
          EmptyView()
        } currentValueLabel: {
          EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(.primary)
      }
    }
  }
}

struct LyricsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 8) {
        if !context.state.previousLine.isEmpty {
          Text(context.state.previousLine).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        Text(context.state.line.isEmpty ? "♪" : context.state.line)
          .font(.title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
        if !context.state.nextLine.isEmpty {
          Text(context.state.nextLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        MiniPlayer(state: context.state)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.center, priority: 1) {
          Text(context.state.line.isEmpty ? "♪" : context.state.line)
            .font(.headline).lineLimit(2).frame(maxWidth: .infinity)
        }
        DynamicIslandExpandedRegion(.bottom) {
          MiniPlayer(state: context.state)
        }
      } compactLeading: {
        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
      } compactTrailing: {
        Text(context.state.line.isEmpty ? "♪" : context.state.line)
          .font(.caption2).lineLimit(1).frame(maxWidth: 70)
      } minimal: {
        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
      }
    }
  }
}

struct DownloadsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DownloadsActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
            .font(.title3)
          Text(context.state.finished ? "Downloads finished" : "Downloading").font(.headline)
          Spacer()
          Text("\(context.state.completed) of \(context.state.total)").font(.subheadline).foregroundStyle(.secondary)
        }
        ProgressView(value: context.state.fraction).tint(.primary)
        if !context.state.current.isEmpty && !context.state.finished {
          Text(context.state.current).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(context.state.completed) of \(context.state.total)").font(.caption)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: context.state.fraction).tint(.primary)
            if !context.state.current.isEmpty && !context.state.finished {
              Text(context.state.current).font(.caption).lineLimit(1)
            }
          }
        }
      } compactLeading: {
        Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
      } compactTrailing: {
        Text("\(Int(context.state.fraction * 100))%").font(.caption2).monospacedDigit()
      } minimal: {
        Image(systemName: "arrow.down.circle")
      }
    }
  }
}
