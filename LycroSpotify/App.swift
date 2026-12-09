import SwiftUI

@main
struct LycroSpotifyApp: App {
    @StateObject private var model = AppModel()
    @State private var showIntro = true
    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView().environmentObject(model)
                if showIntro {
                    IntroView { withAnimation(.easeOut(duration: 0.2)) { showIntro = false } }
                        .transition(.opacity).zIndex(1)
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in if url.isFileURL { model.importHistory([url]) } }
        }
    }
}
