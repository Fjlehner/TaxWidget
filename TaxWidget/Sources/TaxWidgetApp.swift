import SwiftData
import SwiftUI
import TaxEngine

@main
struct TaxWidgetApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if AITrial.isOn { AITrial() } else { HomeView() }
            #else
            HomeView()
            #endif
        }
            .modelContainer(container)
    }

    private let container: ModelContainer = {
        do {
            #if DEBUG
            if SampleReceipts.isOn { return try SampleReceipts.container() }
            #endif
            return try ModelContainer(for: SavedReceipt.self)
        } catch { fatalError("Saved receipts could not be opened: \(error)") }
    }()
}
