import SwiftUI

@main
struct SpaceCleanerApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                OverviewView()
                    .tabItem { Label("Overview", systemImage: "chart.pie") }
                PhotosHomeView()
                    .tabItem { Label("Photos", systemImage: "photo.on.rectangle") }
                FilesCleanerView()
                    .tabItem { Label("Files", systemImage: "folder") }
            }
        }
    }
}

enum Fmt {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()
}
