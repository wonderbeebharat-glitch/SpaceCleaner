import SwiftUI

@MainActor
final class OverviewModel: ObservableObject {
    @Published var storage: (total: Int64, free: Int64)?
    @Published var summary: LibrarySummary?
    @Published var loading = false
    @Published var progress: Double = 0
    @Published var denied = false

    func refreshStorage() { storage = PhotoScanner.deviceStorage() }

    func analyze() async {
        guard await PhotoAccess.request() else { denied = true; return }
        loading = true
        progress = 0
        let s = await Task.detached(priority: .userInitiated) {
            PhotoScanner.summary { p in Task { @MainActor in self.progress = p } }
        }.value
        summary = s
        loading = false
        refreshStorage()
    }
}

struct OverviewView: View {
    @StateObject private var model = OverviewModel()

    var body: some View {
        NavigationStack {
            List {
                if let st = model.storage {
                    Section("iPhone storage") {
                        let used = st.total - st.free
                        ProgressView(value: Double(used), total: Double(max(st.total, 1)))
                            .tint(Double(st.free) / Double(max(st.total, 1)) < 0.1 ? .red : .blue)
                        LabeledContent("Free", value: Fmt.bytes(st.free))
                        LabeledContent("Used", value: "\(Fmt.bytes(used)) of \(Fmt.bytes(st.total))")
                    }
                }

                Section {
                    if model.loading {
                        ProgressView(value: model.progress) { Text("Analyzing library… \(Int(model.progress * 100))%") }
                    } else {
                        Button(model.summary == nil ? "Analyze photo library" : "Analyze again") {
                            Task { await model.analyze() }
                        }
                    }
                    if model.denied {
                        Text("Photo access is off. Turn it on in Settings › Apps › Space Cleaner › Photos › Full Access.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Photo library")
                }

                if let s = model.summary {
                    Section("What's using space") {
                        row("Photos", s.photoCount, s.photoBytes)
                        row("Videos", s.videoCount, s.videoBytes)
                    }
                    Section {
                        row("Videos over 100 MB", s.bigVideoCount, s.bigVideoBytes, hint: "Compress videos")
                        row("Hidden Live Photo videos", s.liveCount, s.liveVideoBytes, hint: "Live Photos → still")
                        row("Screenshots", s.screenshotCount, s.screenshotBytes, hint: "Screenshots")
                        row("Screen recordings", s.recordingCount, s.recordingBytes, hint: "Screen recordings")
                        row("Slo-mo & time-lapse", s.slowmoCount, s.slowmoBytes, hint: "Slo-mo & time-lapse")
                        row("RAW / ProRAW", s.rawCount, s.rawBytes, hint: "RAW photos")
                    } header: {
                        Text("Biggest opportunities")
                    } footer: {
                        Text("Use the Photos tab to clean these up. Duplicates, similar shots, blurry photos and receipts need a deeper scan there.")
                    }
                }

                Section {
                    tip("Offload apps you rarely use", "Settings › General › iPhone Storage › Offload Unused Apps. Removes the app but keeps its data.")
                    tip("WhatsApp media", "WhatsApp › Settings › Storage and Data › Manage Storage. Sort by size and clear forwarded videos.")
                    tip("Old message attachments", "Settings › General › iPhone Storage › Messages › Review Large Attachments. Also set Messages › Keep Messages to 1 Year.")
                    tip("Stop auto-saving chat photos", "WhatsApp › Settings › Chats › Save to Photos: off. Telegram: Settings › Data and Storage › Save to Photos: off.")
                    tip("Streaming downloads", "Netflix, Prime, Spotify and YouTube downloads can be several GB. Delete them inside each app.")
                    tip("Safari & browser data", "Settings › Apps › Safari › Clear History and Website Data.")
                    tip("iCloud Photos", "If you use iCloud Photos, Settings › Photos › Optimize iPhone Storage keeps small versions on the phone.")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } header: {
                    Text("Things only iOS can clean")
                } footer: {
                    Text("iPhone apps can't reach other apps' data, so these are done in Settings or inside each app.")
                }
            }
            .navigationTitle("Overview")
            .onAppear { model.refreshStorage() }
        }
    }

    private func row(_ title: String, _ count: Int, _ bytes: Int64, hint: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                if let hint, bytes > 0 {
                    Text("Photos tab › \(hint)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(Fmt.bytes(bytes)).monospacedDigit().bold()
                Text("\(count) items").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func tip(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).bold()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}
