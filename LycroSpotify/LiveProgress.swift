import Foundation
import ActivityKit

/// Mirrors the busy overlay into a Live Activity (lock screen + Dynamic Island).
final class LiveProgress {
    static let shared = LiveProgress()
    private var activity: Any?
    private var lastPush = Date.distantPast

    func start(_ title: String) {
        guard #available(iOS 16.2, *), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        let st = ProgressAttributes.ContentState(title: title, done: 0, total: 0)
        activity = try? Activity.request(attributes: ProgressAttributes(name: title),
                                         content: .init(state: st, staleDate: nil), pushType: nil)
    }
    func update(_ title: String, _ done: Int, _ total: Int) {
        guard #available(iOS 16.2, *), let a = activity as? Activity<ProgressAttributes> else { return }
        guard Date().timeIntervalSince(lastPush) > 0.7 || done >= total else { return }
        lastPush = Date()
        let st = ProgressAttributes.ContentState(title: title, done: done, total: total)
        Task { await a.update(.init(state: st, staleDate: nil)) }
    }
    func end() {
        guard #available(iOS 16.2, *), let a = activity as? Activity<ProgressAttributes> else { activity = nil; return }
        activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
}
