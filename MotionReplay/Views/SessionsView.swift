import SwiftUI

struct SessionsView: View {
    @State private var sessions: [SessionMetadata] = []
    @State private var pendingDeletion: SessionMetadata?
    @State private var showDeleteAlert = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "还没有会话",
                        systemImage: "figure.run",
                        description: Text("到「录制」页开始一次真实运动，结束后的会话会出现在这里。")
                    )
                } else {
                    List {
                        ForEach(sessions) { metadata in
                            NavigationLink {
                                SessionDetailView(sessionID: metadata.id)
                            } label: {
                                SessionRow(metadata: metadata)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDeletion = metadata
                                    showDeleteAlert = true
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("会话")
            .task { reload() }
            .onReceive(NotificationCenter.default.publisher(for: .sessionsDidChange)) { _ in
                reload()
            }
            .alert("删除这个会话？", isPresented: $showDeleteAlert, presenting: pendingDeletion) { session in
                Button("删除", role: .destructive) {
                    delete(session)
                }
                Button("取消", role: .cancel) { }
            } message: { session in
                Text("将删除「\(session.name)」及全部 GPS、传感器数据，无法恢复。")
            }
            .alert("删除失败", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func reload() {
        sessions = SessionStore.shared.listSessions()
    }

    private func delete(_ session: SessionMetadata) {
        do {
            try SessionStore.shared.deleteSession(id: session.id)
            reload()
        } catch {
            errorMessage = "无法删除会话：\(error.localizedDescription)"
        }
    }
}

private struct SessionRow: View {
    let metadata: SessionMetadata

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(metadata.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if metadata.duration > 0 {
                    Text(Format.duration(metadata.duration))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Text(Format.dateTimeShort(metadata.wallStart))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Label("\(Format.count(metadata.counts.locations)) 定位", systemImage: "location")
                Label("\(Format.count(metadata.counts.deviceMotion)) 运动", systemImage: "gyroscope")
                Label("\(Format.count(metadata.counts.pedometer)) 计步", systemImage: "figure.walk")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}
