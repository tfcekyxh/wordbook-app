import SwiftUI

@main
struct WordbookApp: App {
    @StateObject private var store = WordbookStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
