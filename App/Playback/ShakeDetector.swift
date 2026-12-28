import CoreMotion

/// Feels a shake even with the screen locked. Runs only in the last minute of the sleep timer, to save battery.
@MainActor
final class ShakeDetector {
    var onShake: (() -> Void)?
    private let motion = CMMotionManager()

    func start() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.1
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let force = data?.acceleration else { return }
            let strength = (force.x * force.x + force.y * force.y + force.z * force.z).squareRoot()
            // At rest this is 1. Turning over in bed stays well under 2.
            guard strength > 2.3 else { return }
            MainActor.assumeIsolated { self?.shaken() }
        }
    }

    private func shaken() {
        stop()
        onShake?()
    }

    func stop() {
        if motion.isAccelerometerActive { motion.stopAccelerometerUpdates() }
    }
}
