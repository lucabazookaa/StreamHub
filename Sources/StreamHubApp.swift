import SwiftUI

@main
struct StreamHubApp: App {
    @StateObject private var store = StreamStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
