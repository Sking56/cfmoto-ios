import PlannerState
import SwiftUI
import NavPlanning

@main
struct Nav1App: App {
    @State private var model = PlannerModel(locator: OriginLocator())
    var body: some Scene {
        WindowGroup {
            PlannerScreen(model: model)
                .preferredColorScheme(.dark)
                #if DEBUG && targetEnvironment(simulator)
                .task {
                    if CommandLine.arguments.contains("-sampleRoute"), !model.isDemo {
                        model.toggleDemo()
                        if let first = model.results.first { model.choose(first) }
                    }
                }
                #endif
        }
    }
}
extension OriginLocator: OriginLocating {}
