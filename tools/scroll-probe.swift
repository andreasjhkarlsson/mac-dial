import AppKit
import CoreGraphics
import Foundation

let scrollMask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
var lastQuartzTimestamp: UInt64?
let systemBootTime = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
let timestampFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSS"
    return formatter
}()

func flushOutput() {
    fflush(stdout)
}

// NSEvent.Phase uses different bit values from CGScrollPhase.
func appKitPhaseName(_ rawValue: Int64) -> String {
    switch rawValue {
    case 0: return "none"
    case 1: return "began"
    case 2: return "stationary"
    case 4: return "changed"
    case 8: return "ended"
    case 16: return "cancelled"
    case 32: return "mayBegin"
    default: return "raw:\(rawValue)"
    }
}

func wallTimestamp(uptime: Double) -> String {
    timestampFormatter.string(from: Date(timeIntervalSince1970: systemBootTime + uptime))
}

guard let tap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .listenOnly,
    eventsOfInterest: scrollMask,
    callback: { _, type, event, _ in
        guard type == .scrollWheel else {
            return Unmanaged.passUnretained(event)
        }

        let verticalPoint = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let horizontalPoint = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
        let timestamp = event.timestamp
        let deltaNanoseconds = lastQuartzTimestamp.map { Int64(timestamp - $0) } ?? 0
        lastQuartzTimestamp = timestamp

        if let appKitEvent = NSEvent(cgEvent: event) {
            print(String(
                format: "%@  dt=%8.3fms  pid=%6lld cont=%lld precise=%-5@ phase=%-10@ momentum=%-10@ | pointV=%4lld pointH=%4lld | scrollX=%8.3f scrollY=%8.3f | deltaX=%8.3f deltaY=%8.3f",
                wallTimestamp(uptime: appKitEvent.timestamp) as NSString,
                Double(deltaNanoseconds) / 1_000_000,
                sourcePID, continuous,
                (appKitEvent.hasPreciseScrollingDeltas ? "yes" : "no") as NSString,
                appKitPhaseName(Int64(appKitEvent.phase.rawValue)) as NSString,
                appKitPhaseName(Int64(appKitEvent.momentumPhase.rawValue)) as NSString,
                verticalPoint, horizontalPoint,
                appKitEvent.scrollingDeltaX, appKitEvent.scrollingDeltaY,
                appKitEvent.deltaX, appKitEvent.deltaY))
        }
        flushOutput()
        return Unmanaged.passUnretained(event)
    },
    userInfo: nil
) else {
    fputs("Could not create the event tap. Grant Input Monitoring to Terminal, then restart this probe.\n", stderr)
    exit(1)
}

guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
    fputs("Could not create the event run loop source.\n", stderr)
    exit(1)
}

print("Listening for scroll events. Press Ctrl-C to stop.")
print("local timestamp          dt(ms)    pid cont precise phase      momentum   | pointV pointH | scrollX  scrollY | deltaX  deltaY")
flushOutput()
CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)
CFRunLoopRun()
