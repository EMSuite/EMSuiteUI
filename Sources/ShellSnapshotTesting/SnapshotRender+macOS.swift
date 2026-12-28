// Draws a view for a snapshot on the Mac.
//
// AppKit: NSHostingView and NSWindow host the view so that AppKit-backed controls (pickers, fields, toggles) draw as they do
// on screen; SwiftUI's ImageRenderer leaves those out.

#if os(macOS)
import AppKit
import SwiftUI

extension Snapshot {
    /// The PNG of `view` drawn at `size` points, 2 pixels per point, on the window background of `appearance`, after `settling` seconds.
    public static func render<V: View>(_ view: V, size: CGSize, appearance: SnapshotAppearance, settling: TimeInterval = 0.1) -> Data? {
        let appearanceObject = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        let root = view
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, appearance == .dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = appearanceObject
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearanceObject
        window.contentView = host
        defer { window.close() }
        // Let SwiftUI apply its updates and AppKit lay out the hosted controls.
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(settling))
        host.layoutSubtreeIfNeeded()

        let scale = 2.0
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                            pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        var drawn: Data?
        appearanceObject?.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            drawn = bitmap.representation(using: .png, properties: [:])
        }
        return drawn
    }
}
#endif
