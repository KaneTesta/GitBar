import AppKit
import SwiftUI

@main
struct GitBarApp: App {
    @State private var model = BrowserModel()

    var body: some Scene {
        MenuBarExtra("GitBar", systemImage: "arrow.triangle.branch") {
            PopoverView(model: model)
                .onAppear { model.refresh() }
        }
        .menuBarExtraStyle(.window)
    }
}
