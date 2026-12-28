import ActivityKit

struct CameraActivityAttributes: ActivityAttributes {
    typealias ContentState = CameraSnapshot
    var cameraName: String
}
