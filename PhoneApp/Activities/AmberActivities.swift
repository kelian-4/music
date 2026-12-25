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

private struct GlassActivityBackground: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.showsWidgetContainerBackground) private var showsContainer

  func body(content: Content) -> some View {
    content
      .activityBackgroundTint(showsContainer ? Color.clear : nil)
      .activitySystemActionForegroundColor(.primary)
  }
}

private extension View {
  func glassActivityBackground() -> some View { modifier(GlassActivityBackground()) }
}

private struct CompactProgress: View {
  let state: LyricsActivityAttributes.ContentState

  var body: some View {
    if let start = state.progressStart, let end = state.progressEnd, end > start {
      ProgressView(timerInterval: start...end, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.circular)
      .tint(Color(red: 0.98, green: 0.18, blue: 0.28))
      .frame(width: 22, height: 22)
    } else {
      Image(systemName: "music.note")
    }
  }
}

private struct MiniPlayer: View {
  let state: LyricsActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
        Text(state.title + " · " + state.artist).lineLimit(1)
        Spacer(minLength: 0)
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(.secondary)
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

private struct LyricWindow: View {
  let state: LyricsActivityAttributes.ContentState

  var body: some View {
    ViewThatFits(in: .vertical) {
      rows(previous: true, later: true)
      rows(previous: true, later: false)
      rows(previous: false, later: false)
      row(current, highlighted: true)
      Text(current).font(.headline).lineLimit(4).minimumScaleFactor(0.5)
    }
    .frame(maxWidth: .infinity, maxHeight: 108, alignment: .leading)
  }

  private var current: String { state.line.isEmpty ? "♪" : state.line }

  private func rows(previous: Bool, later: Bool) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if previous && !state.previousLine.isEmpty { row(state.previousLine, highlighted: false) }
      row(current, highlighted: true)
      if !state.nextLine.isEmpty { row(state.nextLine, highlighted: false) }
      if later && !state.laterLine.isEmpty { row(state.laterLine, highlighted: false) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func row(_ text: String, highlighted: Bool) -> some View {
    Text(text)
      .font(.headline)
      .foregroundStyle(.primary.opacity(highlighted ? 1 : 0.35))
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct LyricsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 8) {
        LyricWindow(state: context.state)
        MiniPlayer(state: context.state)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .glassActivityBackground()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
            .font(.title2)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 1) {
            Text(context.state.line.isEmpty ? context.state.title : context.state.line)
              .font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(context.state.title + " · " + context.state.artist)
              .font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.trailing) {
          CompactProgress(state: context.state)
        }
      } compactLeading: {
        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
          .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
      } compactTrailing: {
        CompactProgress(state: context.state)
      } minimal: {
        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
          .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
      }
      .keylineTint(Color(red: 0.98, green: 0.18, blue: 0.28))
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
      .glassActivityBackground()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
            .font(.title2)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 1) {
            Text(context.state.finished ? "Downloads finished" : "Downloading")
              .font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(context.state.current.isEmpty ? "\(context.state.completed) of \(context.state.total)" : context.state.current)
              .font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.trailing) {
          ProgressView(value: context.state.fraction)
            .progressViewStyle(.circular)
            .tint(.white)
            .frame(width: 26, height: 26)
        }
      } compactLeading: {
        Image(systemName: context.state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
          .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
      } compactTrailing: {
        Text("\(Int(context.state.fraction * 100))%").font(.caption2).monospacedDigit()
      } minimal: {
        Image(systemName: "arrow.down.circle")
          .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
      }
      .keylineTint(Color(red: 0.98, green: 0.18, blue: 0.28))
    }
  }
}
