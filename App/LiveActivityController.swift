import ActivityKit
import Foundation

final class LiveActivityController {
    private var activity: Activity<CameraActivityAttributes>?

    private func content(_ s: CameraSnapshot) -> ActivityContent<CameraSnapshot> {
        ActivityContent(state: s, staleDate: Date().addingTimeInterval(180))
    }

    func start(_ snapshot: CameraSnapshot, cameraName: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(
                attributes: CameraActivityAttributes(cameraName: cameraName),
                content: content(snapshot), pushType: nil)
        } catch {
            GoProMonitor.shared.log("Actividad en vivo no disponible: \(error.localizedDescription)")
        }
    }

    func update(_ snapshot: CameraSnapshot) {
        guard let activity else { return }
        let new = content(snapshot)
        Task { await activity.update(new) }
    }

    func endAll() {
        activity = nil
        let old = Activity<CameraActivityAttributes>.activities
        Task {
            for item in old { await item.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
