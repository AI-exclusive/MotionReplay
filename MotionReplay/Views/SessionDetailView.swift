import SwiftUI

struct SessionDetailView: View {
    let sessionID: UUID

    @State private var loaded: LoadedSession?
    @State private var summary: AnalysisSummary?
    @State private var isLoading = true
    @State private var selectedTab: DetailTab = .replay

    enum DetailTab: String, CaseIterable, Identifiable {
        case replay
        case charts
        case analysis
        case export

        var id: String { rawValue }

        var title: String {
            switch self {
            case .replay: return "回放"
            case .charts: return "图表"
            case .analysis: return "分析"
            case .export: return "导出"
            }
        }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView("读取会话…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loaded {
                VStack(spacing: 0) {
                    Picker("页面", selection: $selectedTab) {
                        ForEach(DetailTab.allCases) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    Divider()

                    Group {
                        switch selectedTab {
                        case .replay:
                            ReplayView(session: loaded)
                        case .charts:
                            SensorChartsView(session: loaded)
                        case .analysis:
                            AnalysisView(summary: summary ?? AnalysisEngine.summary(for: loaded))
                        case .export:
                            ExportView(session: loaded)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView(
                    "无法读取会话",
                    systemImage: "exclamationmark.triangle",
                    description: Text("会话文件可能已被删除或损坏。")
                )
            }
        }
        .navigationTitle(loaded?.metadata.name ?? "会话")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sessionID) {
            await loadSession()
        }
    }

    private func loadSession() async {
        isLoading = true
        let id = sessionID
        let result = await Task.detached(priority: .userInitiated) {
            SessionStore.shared.loadSession(id: id)
        }.value
        await MainActor.run {
            loaded = result
            summary = result.map { AnalysisEngine.summary(for: $0) }
            isLoading = false
        }
    }
}
