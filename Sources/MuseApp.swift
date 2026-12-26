import SwiftUI
import AVFoundation

@main
struct MuseApp: App {
    init() {
        // Allow web voice playback / calls to keep audio session active.
        try? AVAudioSession.sharedInstance().setCategory(
            .playAndRecord, mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth])
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
