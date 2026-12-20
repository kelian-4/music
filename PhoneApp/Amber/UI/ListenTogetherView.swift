import SwiftUI

struct ListenTogetherView: View {
  @Bindable private var party = ListenTogether.shared
  @State private var joinText = ""

  var body: some View {
    Form {
      if party.inParty {
        Section {
          LabeledContent("Code") { Text(party.code).font(.title3.monospaced().weight(.semibold)).textSelection(.enabled) }
          ShareLink(item: String(format: String(localized: "Join my Amber party with the code %@"), party.code)) {
            Label("Share code", systemImage: "square.and.arrow.up")
          }
          LabeledContent("Status") {
            switch party.connection {
            case .live: Text("Connected").foregroundStyle(.green)
            case .connecting: Text("Connecting…").foregroundStyle(.secondary)
            case .offline: Text("Offline").foregroundStyle(.secondary)
            }
          }
        }
        Section {
          ForEach(party.members) { member in
            HStack {
              Image(systemName: member.isHost ? "crown.fill" : "person.fill")
                .foregroundStyle(member.isHost ? Color.yellow : Color.secondary)
              Text(member.name)
              Spacer()
              if !member.connected { Text("Away").font(.footnote).foregroundStyle(.secondary) }
              if party.isHost, !member.isHost {
                Button("Remove", role: .destructive) { party.kick(member) }.font(.footnote).buttonStyle(.borderless)
              }
            }
          }
        } header: {
          Text("\(party.members.count) of \(party.maxMembers)")
        }
        if party.isHost {
          Section {
            Toggle("Host controls playback", isOn: Binding(get: { party.hostOnlyControl }, set: { party.setHostOnly($0) }))
          } footer: {
            Text("When on, only you can play, pause, skip and change the song.")
          }
        }
        Section {
          Button("Leave party", role: .destructive) { party.leave() }
        }
      } else {
        Section {
          TextField("Server address", text: $party.server)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
          TextField("Your name", text: $party.displayName)
        } header: {
          Text("Server")
        } footer: {
          Text("Listen Together needs a Listen Together server. Enter its address, or open an invite link that contains it.")
        }
        Section {
          Button { party.start() } label: { Label("Start a party", systemImage: "person.2.wave.2") }
            .disabled(party.busy)
        }
        Section {
          TextField("Party code or invite link", text: $joinText)
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
          Button("Join") { party.join(joinText) }
            .disabled(party.busy || joinText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if party.busy { Section { ProgressView() } }
      }
      if let error = party.error { Section { Text(error).foregroundStyle(.red) } }
    }
    .navigationTitle(Text("Listen Together"))
    .navigationBarTitleDisplayMode(.inline)
  }
}
