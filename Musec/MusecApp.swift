import SwiftUI

@main
struct MusecApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var theme = Theme()
    @StateObject private var particles = ParticleSettings()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(theme)
                .environmentObject(particles)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @AppStorage("userName") private var userName = ""
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    var body: some View {
        ZStack {
            if userName.isEmpty {
                GreetingView { userName = $0 }.transition(.opacity)
            } else {
                MainView().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: userName.isEmpty)
        .tint(theme.accent)
        .onAppear {
            player.onPlay = { library.addPlay($0) }
            player.onTime = { library.addTime($0, $1) }
        }
    }
}
