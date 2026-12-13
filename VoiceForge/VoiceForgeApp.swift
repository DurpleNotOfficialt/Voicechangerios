import SwiftUI

@main
struct VoiceForgeApp: App {
    @StateObject private var engine = VoiceEngine()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
    }
}
