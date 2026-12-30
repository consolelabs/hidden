import Foundation
import IOKit.pwr_mgt

// Whether an AirDrop is in progress. The restriction hides its Accept and Decline
// banner too (#699), and nothing announces a transfer, so this polls.
protocol AirDropActivityMonitoring: AnyObject {
    // A failed read doesn't mean a transfer ended.
    var isActive: Bool? { get }
    // Runs on the main queue once a second. Nothing is polled while nil.
    var onPoll: (() -> Void)? { get set }
}

// The engine's default, as NoCaptureActivity is for capture.
final class NoAirDropActivity: AirDropActivityMonitoring {
    let isActive: Bool? = false
    var onPoll: (() -> Void)?
}

// sharingd keeps the Mac awake with a power assertion named "AirDrop" from the
// request until the transfer ends (measured on 27.3.1). Reading assertions needs
// no permission and says nothing about the sender or the files.
final class AirDropActivityMonitor: AirDropActivityMonitoring {
    private var timer: Timer?

    var onPoll: (() -> Void)? {
        didSet {
            timer?.invalidate()
            timer = onPoll == nil ? nil : .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.onPoll?()
            }
            timer?.tolerance = 0.2
        }
    }

    deinit {
        timer?.invalidate()
    }

    var isActive: Bool? {
        var assertions: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
              let byProcess = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
        return byProcess.values.joined().contains(where: Self.isAirDrop)
    }

    static func isAirDrop(_ assertion: [String: Any]) -> Bool {
        return assertion["Process Name"] as? String == "sharingd"
            && assertion[kIOPMAssertionNameKey] as? String == "AirDrop"
            && assertion[kIOPMAssertionTypeKey] as? String == kIOPMAssertionTypePreventUserIdleSystemSleep
    }
}
