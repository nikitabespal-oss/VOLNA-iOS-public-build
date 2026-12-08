import CoreMotion
import Combine
import Foundation

@MainActor final class ShakeMonitor: ObservableObject {
    let events = PassthroughSubject<Int, Never>()
    private let motion = CMMotionManager()
    private var detector = ShakeDetector()
    func start() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        detector = ShakeDetector()
        motion.accelerometerUpdateInterval = 1.0 / 25
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let a = data?.acceleration else { return }
            let magnitude = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            Task { @MainActor [weak self] in
                guard let self, self.detector.sample(magnitude: magnitude, time: ProcessInfo.processInfo.systemUptime) else { return }
                self.events.send(1)
            }
        }
    }
    func stop() { motion.stopAccelerometerUpdates() }
    deinit { motion.stopAccelerometerUpdates() }
}
