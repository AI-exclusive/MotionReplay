import SwiftUI

struct RootView: View {
    @StateObject private var recorder = RecordingController()

    var body: some View {
        TabView {
            RecordView(controller: recorder)
                .tabItem {
                    Label("录制", systemImage: "record.circle")
                }

            SessionsView()
                .tabItem {
                    Label("会话", systemImage: "list.bullet.rectangle.portrait")
                }

            AboutView()
                .tabItem {
                    Label("说明", systemImage: "info.circle")
                }
        }
    }
}
