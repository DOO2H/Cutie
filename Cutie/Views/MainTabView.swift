import SwiftUI

struct MainTabView: View {
    @StateObject private var studioVM = StudioViewModel()
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            StudioView(vm: studioVM, selectedTab: $selectedTab)
                .tabItem {
                    Label("الاستوديو", systemImage: "wand.and.stars")
                }
                .tag(0)

            VoicesLibraryView(studioVM: studioVM, selectedTab: $selectedTab)
                .tabItem {
                    Label("الأصوات", systemImage: "waveform")
                }
                .tag(1)

            OutputsLibraryView()
                .tabItem {
                    Label("المخرجات", systemImage: "music.note.list")
                }
                .tag(2)

            LogsAndSettingsView(studioVM: studioVM)
                .tabItem {
                    Label("السجل والإعدادات", systemImage: "terminal.fill")
                }
                .tag(3)
        }
        .tint(Color(red: 0.92, green: 0.28, blue: 0.62))
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
    }
}
