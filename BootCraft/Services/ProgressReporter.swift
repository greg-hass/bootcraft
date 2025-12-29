import Foundation

/// Protocol for progress reporting entities
protocol ProgressReporter: AnyObject {
    func updateProgress(_ progress: Double, step: String)
    func setBusy(_ isBusy: Bool)
}
