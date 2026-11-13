import SwiftUI

@main
struct HDDHapticApp: App {
    var body: some Scene {
        WindowGroup {
            SeekView()
                .preferredColorScheme(.dark)
        }
    }
}
