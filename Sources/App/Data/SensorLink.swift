import Foundation
import CoreBluetooth
import os.log

/// Listens to the G7 alongside the Dexcom app and passes on what it hears.
/// It only reads. It never pairs with, calibrates, starts or stops the sensor.
final class SensorLink {
    enum Status: String, Equatable { case searching, following, warmingUp, unavailable, ended }

    /// Called on the main queue. `live` marks the reading the sensor has just made.
    var onReadings: (([GlucoseReading], _ live: Bool) -> Void)?
    var onStatus: ((Status) -> Void)?

    private(set) var sensorName: String?
    private(set) var status: Status { didSet { if status != oldValue { onStatus?(status) } } }

    private let log = Logger(subsystem: "com.z8es.sukkari", category: "sensor")
    private let defaults: UserDefaults
    private var sensor: G7Sensor?

    private static let graceBeforeRescan: TimeInterval = 15 * 60
    private enum Key {
        static let sensorID = "sensorID"
        static let suspectedEnd = "suspectedSessionEnd"
        static let start = "sensorStart", length = "sensorLength"
    }

    /// When the sensor in use was started, and when its ten or fifteen days are up. It then goes on for a grace of twelve hours.
    var sensorStart: Date? { sensorName == nil ? nil : defaults.object(forKey: Key.start) as? Date }
    var sensorEnd: Date? { sensorStart.map { $0.addingTimeInterval(defaults.object(forKey: Key.length) as? Double ?? G7Sensor.defaultLifetime) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sensorName = defaults.string(forKey: Key.sensorID)
        status = sensorName == nil ? .searching : .following
    }

    /// Must run at launch, also in the background: iOS wakes the app for the sensor's Bluetooth.
    func start() {
        let sensor = G7Sensor(sensorID: sensorName)
        sensor.delegate = self
        self.sensor = sensor
        resumeGracePeriod()
    }

    func resume() {
        sensor?.resumeScanning()
        checkGracePeriod()
    }

    func findNewSensor() {
        for key in [Key.sensorID, Key.suspectedEnd, Key.start, Key.length] { defaults.removeObject(forKey: key) }
        sensorName = nil
        status = .searching
        sensor?.scanForNewSensor()
    }

    // MARK: End of session

    /// A dropped link can look like a finished sensor. Wait before letting go of it.
    private func startGracePeriod() {
        guard defaults.object(forKey: Key.suspectedEnd) == nil else { return }
        defaults.set(Date(), forKey: Key.suspectedEnd)
        resumeGracePeriod()
    }

    private func resumeGracePeriod() {
        guard let start = defaults.object(forKey: Key.suspectedEnd) as? Date else { return }
        let left = max(0, start.addingTimeInterval(Self.graceBeforeRescan).timeIntervalSinceNow)
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + left + 1) { [weak self] in self?.checkGracePeriod() }
    }

    private func checkGracePeriod() {
        guard let start = defaults.object(forKey: Key.suspectedEnd) as? Date,
              Date().timeIntervalSince(start) >= Self.graceBeforeRescan else { return }
        findNewSensor()
    }

    private func handle(_ message: G7GlucoseMessage, activatedAt: Date) {
        defaults.removeObject(forKey: Key.suspectedEnd)
        // The sensor counts seconds, so the start it gives moves a little with every reading.
        if abs((sensorStart ?? .distantPast).timeIntervalSince(activatedAt)) > 600 { defaults.set(activatedAt, forKey: Key.start) }
        let state = message.algorithmState
        if state.sensorFailed || state == .known(.sessionEnded) {
            findNewSensor()
            status = .ended
            return
        }
        guard state.hasReliableGlucose, let glucose = message.glucose else {
            status = state.isInWarmup ? .warmingUp : .unavailable
            return
        }
        status = .following
        onReadings?([GlucoseReading(date: activatedAt.addingTimeInterval(TimeInterval(message.glucoseTimestamp)),
                                    mgdl: Int(glucose), rate: message.trend)], true)
    }
}

/// G7Sensor calls these on its own queue; everything that touches state hops to the main queue.
extension SensorLink: G7SensorDelegate {
    func sensor(_ sensor: G7Sensor, didDiscoverNewSensor name: String, activatedAt: Date) -> Bool {
        DispatchQueue.main.async {
            self.defaults.set(name, forKey: Key.sensorID)
            self.sensorName = name
        }
        return true
    }

    func sensor(_ sensor: G7Sensor, didRead glucose: G7GlucoseMessage) {
        // The same clock arithmetic G7Sensor uses for its activation date.
        let activatedAt = sensor.activationDate ?? Date().addingTimeInterval(-TimeInterval(glucose.messageTimestamp))
        DispatchQueue.main.async { self.handle(glucose, activatedAt: activatedAt) }
    }

    func sensor(_ sensor: G7Sensor, didReadBackfill backfill: [G7BackfillMessage]) {
        guard let activatedAt = sensor.activationDate else { return }
        let missed = backfill.compactMap { entry -> GlucoseReading? in
            guard entry.hasReliableGlucose, let glucose = entry.glucose else { return nil }
            return GlucoseReading(date: activatedAt.addingTimeInterval(TimeInterval(entry.timestamp)), mgdl: Int(glucose), rate: entry.trend)
        }
        DispatchQueue.main.async {
            self.defaults.removeObject(forKey: Key.suspectedEnd)
            if !missed.isEmpty { self.onReadings?(missed, false) }
        }
    }

    func sensorDisconnected(_ sensor: G7Sensor, suspectedEndOfSession: Bool) {
        // The G7 hangs up after every reading; only a hang-up without a reading is a warning.
        guard suspectedEndOfSession else { return }
        DispatchQueue.main.async { self.startGracePeriod() }
    }

    func sensor(_ sensor: G7Sensor, didError error: Error) {
        log.error("Sensor: \(String(describing: error), privacy: .public)")
    }

    func sensorDidConnect(_ sensor: G7Sensor, name: String) {}
    func sensor(_ sensor: G7Sensor, logComms comms: String) {}
    func sensor(_ sensor: G7Sensor, didReceive extendedVersion: ExtendedVersionMessage) {
        // The length it reports includes the grace.
        let length = extendedVersion.sessionLength - G7Sensor.gracePeriod
        guard length > 86400 else { return }
        DispatchQueue.main.async { self.defaults.set(length, forKey: Key.length) }
    }
    func sensorConnectionStatusDidUpdate(_ sensor: G7Sensor) {}
}
