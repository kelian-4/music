import SwiftUI

struct QueueView: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var held: UUID?
  @State private var originSlot = 0
  @AppStorage("show_queue_history") private var showHistory = false
  @AppStorage("automix") private var automix = false
  private var played: [Int] { Array(player.queue.indices.filter { $0 < player.index }) }
  private var upcoming: [Int] { Array(player.queue.indices.filter { $0 > player.index }) }
  private func indices(_ tier: QueueTier) -> [Int] {
    upcoming.filter { (player.queue[$0].queueTier ?? .context) == tier }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 12) {
        modeButton("Shuffle", symbol: "shuffle", active: player.shuffle) { player.shuffle.toggle() }
        modeButton("Repeat", symbol: player.repeatMode == 1 ? "repeat.1" : "repeat",
          active: player.repeatMode > 0) {
            player.repeatMode = player.repeatMode == 0 ? 2 : player.repeatMode == 2 ? 1 : 0
          }
        modeButton("Autoplay", symbol: "infinity", active: player.autoplay) {
          app.settings.autoplay.toggle()
          player.autoplay = app.settings.autoplay
          app.save()
        }
        modeButton("Automix", symbol: "wand.and.stars", active: automix) {
          automix.toggle()
          player.automixChanged()
        }
      }.padding(.top, 0)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            if showHistory && !played.isEmpty {
              heading(String(localized: "History"), top: 0)
              ForEach(played, id: \.self) { index in
                Button {
                  player.jumpToQueueEntry(index)
                } label: {
                  VStack(alignment: .leading, spacing: 0) {
                    Text(player.queue[index].title).font(.system(size: 16)).lineLimit(1)
                    Text(player.queue[index].artist).font(.system(size: 13)).lineLimit(1)
                      .foregroundStyle(.white.opacity(0.55))
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.vertical, 6)
                  .opacity(0.6)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
              Spacer().frame(height: 16)
            }
            Text("Continue Playing").font(.system(size: 17, weight: .semibold))
              .padding(.bottom, 14).id("upcoming").accessibilityIdentifier("queueUpcomingTitle")
            let manual = indices(.user)
            if !manual.isEmpty {
              HStack {
                heading("Next in queue")
                Spacer()
                clearButton
              }
              section(manual)
            }
            let context = indices(.context)
            if !context.isEmpty {
              section(context)
            }
            let autoplay = indices(.autoplay)
            if player.autoplay || !autoplay.isEmpty {
              HStack(spacing: 8) {
                Image(systemName: "infinity").font(.amber(size: 18)).foregroundStyle(
                  .white.opacity(0.75))
                VStack(alignment: .leading, spacing: 0) {
                  Text("Autoplay").font(.amber(size: 16, weight: .medium))
                  Text(
                    autoplay.isEmpty
                      ? "Similar songs will play next" : "Similar songs in your queue"
                  )
                  .font(.amber(size: 14)).foregroundStyle(.white.opacity(0.55))
                }
              }.padding(.vertical, 14)
              section(autoplay)
            }
          }
        }.scrollIndicators(.hidden)
          .mask {
            VStack(spacing: 0) {
              Color.white
              LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 28)
            }
          }
          .onAppear { if showHistory { proxy.scrollTo("upcoming", anchor: .top) } }
          .onChange(of: player.current?.queueEntryID) { _, _ in
            if held == nil {
              withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo("upcoming", anchor: .top)
              }
            }
          }
      }
    }.foregroundStyle(.white)
  }
  private func modeButton(_ title: LocalizedStringKey, symbol: String, active: Bool,
    action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
        .contentTransition(.symbolEffect(.replace))
        .animation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.26), value: symbol)
        .frame(maxWidth: .infinity).frame(height: 38)
        .foregroundStyle(active ? .black.opacity(0.7) : .white)
        .background(.white.opacity(active ? 0.6 : 0.12), in: Capsule())
    }.buttonStyle(QueueModePressStyle(reducedMotion: app.settings.reduceAnimation || reduceMotion))
      .accessibilityLabel(title).accessibilityIdentifier("queue-" + symbol)
      .accessibilityAddTraits(active ? [.isSelected] : [])
  }
  private var clearButton: some View {
    Button("Clear", action: player.clearManualQueue)
      .font(.amber(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.75))
      .padding(.horizontal, 8).padding(.vertical, 4).buttonStyle(.plain)
  }
  private func heading(_ title: String, top: CGFloat = 16) -> some View {
    Text(title).font(.amber(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.75))
      .padding(.top, top).padding(.bottom, 6)
  }
  private func section(_ indices: [Int]) -> some View {
    ForEach(
      indices.enumerated().map { slot, index in
        QueueRowReference(
          id: player.queue[index].queueEntryID?.uuidString ?? "entry-\(index)",
          index: index, slot: slot)
      }
    ) { reference in
      queueRow(reference.index, section: indices, slot: reference.slot, current: false)
    }
  }
  private func queueRow(_ index: Int, section: [Int], slot: Int, current: Bool) -> some View {
    let song = player.queue[index]
    return HStack(spacing: 0) {
      Button {
        player.jumpToQueueEntry(index)
      } label: {
        HStack(spacing: 12) {
          Artwork(
            url: song.thumbnailURL, radius: 6,
            contentMode: song.videoThumbnail == true ? .fit : .fill
          ).frame(width: 48, height: 48)
          VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
              Text(song.title).font(.system(size: 17)).lineLimit(1)
              if song.isExplicit == true { ExplicitBadge() }
            }
              .foregroundStyle(.white.opacity(current ? 1 : 0.92))
            Text(song.artist).font(.system(size: 14)).lineLimit(1)
              .foregroundStyle(.white.opacity(0.55))
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      if !current {
        Image(systemName: "line.3.horizontal").font(.system(size: 19))
          .frame(width: 34, height: 44)
          .foregroundStyle(.white.opacity(0.4)).padding(.leading, 6)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global)
              .onChanged { value in
                guard let entry = song.queueEntryID else { return }
                if held == nil {
                  held = entry
                  originSlot = slot
                }
                guard held == entry,
                  let source = player.queue.firstIndex(where: { $0.queueEntryID == entry }),
                  !section.isEmpty
                else { return }
                let targetSlot = min(
                  max(0, originSlot + Int((value.translation.height / 56).rounded())),
                  section.count - 1)
                let destination = section[targetSlot]
                if source != destination {
                  withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.2)) {
                    player.moveQueueEntry(from: source, to: destination)
                  }
                }
              }.onEnded { _ in held = nil })
      }
    }.padding(.vertical, 4).contextMenu {
      Button(role: .destructive) { player.removeQueueEntry(index) } label: {
        Label("Remove from Queue", systemImage: "minus.circle")
      }
    }.background(
      held == song.queueEntryID && held != nil ? .white.opacity(0.06) : .clear,
      in: RoundedRectangle(cornerRadius: 8))
  }
}

private struct QueueModePressStyle: ButtonStyle {
  let reducedMotion: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reducedMotion ? 0.94 : 1)
      .brightness(configuration.isPressed ? 0.04 : 0)
      .animation(reducedMotion ? nil : .smooth(duration: 0.22), value: configuration.isPressed)
  }
}

private struct QueueRowReference: Identifiable {
  let id: String
  let index: Int
  let slot: Int
}
