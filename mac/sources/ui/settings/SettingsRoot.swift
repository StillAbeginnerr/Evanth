// The settings window: the sidebar of tabs and the page for the selected one.
import AppKit
import SwiftUI

struct SettingsRoot: View {
    @ObservedObject var ui = UIState.shared
    private let tabs: [(Tab, String)] = [
        (.memory, "brain"), (.rules, "list.bullet.rectangle"), (.history, "clock.arrow.circlepath"),
        (.routines, "clock.arrow.2.circlepath"), (.leads, "person.2.wave.2"), (.improve, "leaf"), (.commands, "command"), (.apps, "macwindow.on.rectangle"),
        (.usage, "dollarsign.circle"), (.settings, "gearshape"),
    ]

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Tab?>(get: { ui.tab }, set: { if let t = $0 { ui.tab = t } })) {
                ForEach(tabs, id: \.0) { t in
                    Label(t.0.rawValue, systemImage: t.1).tag(t.0)
                }
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            switch ui.tab {
            case .memory, .chat: MemoryView()
            case .rules: RulesView()
            case .history: HistoryView()
            case .usage: UsageView()
            case .settings: SettingsView()
            case .commands: CommandsView()
            case .routines: RoutinesView()
            case .leads: LeadsView()
            case .improve: ImproveView()
            case .apps: AppsView()
            }
        }
        .scrollContentBackground(.hidden)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .frame(minWidth: 720, minHeight: 500)
    }
}
