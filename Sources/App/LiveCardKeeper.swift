import ActivityKit
import Foundation

/// Keeps one live card on the Lock Screen. iOS lets a card start only while the app is on screen or from
/// one of its own buttons, and ends it after eight hours, so opening the app also renews it.
final class LiveCardKeeper {
    private var startedAt: Date?

    private var current: Activity<LiveCard>? { Activity<LiveCard>.activities.first { $0.activityState == .active || $0.activityState == .stale } }

    func show(_ state: LiveCard.ContentState, mayStart: Bool) {
        let content = ActivityContent(state: state, staleDate: state.date.addingTimeInterval(ReadingLog.staleAfter), relevanceScore: state.units == nil ? 50 : 100)
        let running = current
        let old = startedAt.map { Date().timeIntervalSince($0) > 4 * 3600 } ?? (running != nil)
        if let running, !(mayStart && old) {
            Task { await running.update(content) }
            return
        }
        guard mayStart, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let outgoing = Activity<LiveCard>.activities
        do {
            _ = try Activity.request(attributes: LiveCard(), content: content, pushType: nil)
            startedAt = Date()
            Task { for a in outgoing { await a.end(nil, dismissalPolicy: .immediate) } }
        } catch {
            if let running { Task { await running.update(content) } }
        }
    }

    func hide() {
        startedAt = nil
        let all = Activity<LiveCard>.activities
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}
