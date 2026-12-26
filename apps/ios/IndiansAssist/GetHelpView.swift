import IASession
import ReplayKit
import SwiftUI
import UIKit

/// Get help (section 17.4): enter the code, read the consent screen, then start the broadcast from the system picker.
/// The wording is said before and during sharing.
struct GetHelpView: View {
    @EnvironmentObject var model: AppModel
    @State private var scanning = false
    private let viewOnly = "The technician can see your screen. They cannot control your iPhone; Apple does not allow it."

    var body: some View {
        Form {
            if !model.consented {
                Section("Support code") {
                    TextField("12 digits or a link", text: $model.codeText)
                        .keyboardType(.asciiCapable).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: model.codeText) { _ in model.codeError = nil }
                    HStack {
                        Button("Paste") {
                            if let s = UIPasteboard.general.string {
                                model.codeText = s
                                model.tokenSource = .clipboard
                            }
                        }
                        Spacer()
                        Button("Scan QR") { scanning = true }
                    }
                    if let e = model.codeError {
                        Text(e).foregroundStyle(.red).font(.footnote)
                    }
                }
                Section("Before you share") {
                    Text(viewOnly)
                    Text("You can stop at any time from the red bar at the top of the screen or from Control Centre.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("I understand, continue") { _ = model.consent() }
                        .disabled(model.codeText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                Section("Start sharing") {
                    Text(viewOnly)
                    Text("Tap the button below, then Start Broadcast.").font(.footnote).foregroundStyle(.secondary)
                    BroadcastPicker()
                        .frame(width: 64, height: 64)
                        .frame(maxWidth: .infinity)
                }
                if let note = model.note {
                    Section("Session") {
                        Text(note.technician.map { "\(note.state.capitalized) with \($0)" } ?? note.state.capitalized)
                        if let code = note.securityCode {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Security code").font(.footnote).foregroundStyle(.secondary)
                                Text(code).font(.title2.monospacedDigit().bold())
                                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
                                Text("Read it out if the technician asks. If theirs is different, stop sharing.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(note.chat, id: \.self) { Text($0) }
                        ForEach(note.files, id: \.self) { Label($0, systemImage: "doc") }
                        Button("Dismiss summary", role: .destructive) { model.dismissNote() }
                    }
                    if let offer = note.pendingFile {
                        FileOfferSection(offer: offer, technician: note.technician)
                    }
                }
                if !model.received.isEmpty {
                    Section("Files from the technician") {
                        ForEach(model.received, id: \.self) { url in
                            ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "doc") }
                        }
                        .onDelete { $0.map { model.received[$0] }.forEach(model.deleteReceived) }
                        Text("IndiansAssist never opens these files. Use Share to keep one in Files or another app.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Use another code", role: .cancel) { model.cancel() }
                }
            }
        }
        .navigationTitle("Get help")
        .sheet(isPresented: $scanning) {
            QRScannerView { text in
                model.codeText = text
                model.tokenSource = .manual
                scanning = false
            }
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in model.refreshNote() }
    }
}

/// The system broadcast picker, preset to this app's extension, microphone off.
struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        v.preferredExtension = "com.indiansassist.ios.broadcast"
        v.showsMicrophoneButton = false
        return v
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

/// C §6.1 F4 on iOS: the file the technician offered, with Save and Decline (the same answer the notification gives).
struct FileOfferSection: View {
    @EnvironmentObject var model: AppModel
    let offer: IncomingOffer
    let technician: String?

    var body: some View {
        Section("\(technician ?? "The technician") wants to send you a file") {
            Label(offer.name, systemImage: "doc")
            Text(ByteCountFormatter.string(fromByteCount: offer.size, countStyle: .file)).foregroundStyle(.secondary)
            if offer.executable {
                Text("This type of file can run programs on a computer. Save it only if you expected it.")
                    .foregroundStyle(.red).font(.footnote)
            }
            HStack {
                Button("Save") { model.answerFile(offer.fileId, accept: true) }
                Spacer()
                Button("Decline", role: .destructive) { model.answerFile(offer.fileId, accept: false) }
            }
            .buttonStyle(.borderless)
            Text("Not answered in a minute, it is declined.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
