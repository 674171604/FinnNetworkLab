import SwiftUI

@main struct FinnNetworkLabApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            MainView().environmentObject(model)
                .frame(minWidth: 900, minHeight: 620)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1120, height: 760)
        Settings { SettingsView().environmentObject(model) }
    }
}
