import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// The phone's own alarm, for lows only: it sounds through silent mode and Focus (iOS 26 and later).
enum LoudAlarm {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case night, always, off
        var id: String { rawValue }
        var label: String { self == .night ? "ليلاً فقط" : self == .always ? "دائماً" : "إيقاف" }

        /// Night runs from 11 pm to 9 am.
        func rings(at date: Date, calendar: Calendar = .current) -> Bool {
            switch self {
            case .off: return false
            case .always: return true
            case .night: let h = calendar.component(.hour, from: date); return h >= 23 || h < 9
            }
        }
    }

    static var isAvailable: Bool { if #available(iOS 26.0, *) { return true } else { return false } }

    static func allow() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return (try? await AlarmManager.shared.requestAuthorization()) == .authorized }
        #endif
        return false
    }

    static func isAllowed() -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .authorized }
        #endif
        return false
    }

    /// One alarm at a time: a new one replaces one that is still ringing.
    private static let id = UUID(uuidString: "5A1F0C1E-70AD-4B7E-9C55-0A1B2C3D4E5F")!

    static func ring(_ title: String) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            guard AlarmManager.shared.authorizationState == .authorized else { return }
            Task {
                let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title),
                                                    stopButton: AlarmButton(text: "إيقاف", textColor: .white, systemImageName: "checkmark"))
                let attributes = AlarmAttributes<LowAlarm>(presentation: AlarmPresentation(alert: alert), metadata: LowAlarm(), tintColor: Theme.low)
                let configuration = AlarmManager.AlarmConfiguration<LowAlarm>(schedule: .fixed(Date().addingTimeInterval(2)), attributes: attributes)
                try? AlarmManager.shared.stop(id: id)
                try? AlarmManager.shared.cancel(id: id)
                _ = try? await AlarmManager.shared.schedule(id: id, configuration: configuration)
            }
        }
        #endif
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
nonisolated struct LowAlarm: AlarmMetadata {}
#endif
