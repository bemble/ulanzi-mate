import AppKit
import UlanziDevices
import UlanziTransport

/// The color of a device's status dot, used both in the menu bar and in the
/// menu rows (spec 0002 › Menu-bar indicator).
enum IndicatorColor: Equatable {
    case gray, red, orange, yellow, green

    static func of(model: DeviceModel, count: Int, vibeKey: VibeKeyStatus?, d100h: BLEDeviceInfo? = nil) -> Self {
        guard count > 0 else { return .gray }
        if model == .d100h {
            return d100h?.batteryPercent.map(of(batteryPercent:)) ?? .green
        }
        guard let vibeKey else { return .green }
        if vibeKey.power == .off {
            return .gray
        }
        // Stale (asleep) keeps the last known battery color.
        guard let percent = vibeKey.battery?.percent else { return .green }
        return of(batteryPercent: percent)
    }

    static func of(batteryPercent percent: Int) -> Self {
        if percent <= 10 {
            return .red
        }
        if percent <= 20 {
            return .orange
        }
        if percent <= 30 {
            return .yellow
        }
        return .green
    }

    var nsColor: NSColor {
        switch self {
        case .gray: .systemGray
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        }
    }

    var accessibilityName: String {
        switch self {
        case .gray: "off or disconnected"
        case .red: "battery 10 % or less"
        case .orange: "battery 20 % or less"
        case .yellow: "battery 30 % or less"
        case .green: "OK"
        }
    }
}

/// Draws the menu-bar label: the dial symbol plus a vertical column of dots.
enum StatusIndicator {
    static let height: CGFloat = 18
    private static let symbolWidth: CGFloat = 18
    private static let gap: CGFloat = 3
    private static let maxDot: CGFloat = 6
    private static let dotSpacing: CGFloat = 2

    /// Dot diameter for `count` dots stacked in the available height.
    static func dotDiameter(count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let available = height - CGFloat(count - 1) * dotSpacing
        return min(maxDot, (available / CGFloat(count)).rounded(.down))
    }

    static func size(dotCount: Int) -> NSSize {
        let dotsWidth = dotCount > 0 ? gap + dotDiameter(count: dotCount) : 0
        return NSSize(width: symbolWidth + dotsWidth, height: height)
    }

    static func image(dots: [IndicatorColor]) -> NSImage {
        let size = size(dotCount: dots.count)
        let symbol = NSImage(systemSymbolName: "dial.medium", accessibilityDescription: nil)
        let image = NSImage(size: size, flipped: false) { _ in
            // Drawn at render time, so labelColor follows the menu bar's appearance.
            if let symbol {
                let tinted = symbol.withSymbolConfiguration(.init(paletteColors: [.labelColor])) ?? symbol
                let symbolSize = tinted.size
                let origin = NSPoint(x: (symbolWidth - symbolSize.width) / 2, y: (height - symbolSize.height) / 2)
                tinted.draw(in: NSRect(origin: origin, size: symbolSize))
            }
            let diameter = dotDiameter(count: dots.count)
            let columnHeight = CGFloat(dots.count) * diameter + CGFloat(max(0, dots.count - 1)) * dotSpacing
            var dotY = (height + columnHeight) / 2 - diameter // top dot first
            for color in dots {
                color.nsColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: symbolWidth + gap, y: dotY, width: diameter, height: diameter)).fill()
                dotY -= diameter + dotSpacing
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
