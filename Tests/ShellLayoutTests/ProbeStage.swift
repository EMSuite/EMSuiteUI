import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A view of a given size in a window that is never shown, and where the platform views in it (`ProbeView`) stand.
@MainActor final class ProbeStage {
    private let window: PlatformWindow
    private let controller: PlatformViewController
    private let host: PlatformView

    init<Content: View>(size: CGSize, @ViewBuilder content: () -> Content) {
        let controller = PlatformHostingController(rootView: content().frame(width: size.width, height: size.height))
        self.controller = controller
        host = controller.view
        #if os(macOS)
        _ = NSApplication.shared
        window = PlatformWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        #else
        window = PlatformWindow(frame: CGRect(origin: .zero, size: size))
        controller.safeAreaRegions = []
        window.rootViewController = controller
        window.isHidden = false
        #endif
        host.frame = CGRect(origin: .zero, size: size)
    }

    /// The probe's frame in the window's content, whole points.
    func frame(of probe: PlatformProbe) -> CGRect {
        settle()
        let frame = probe.convert(probe.bounds, to: host)
        return CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
    }

    /// Whether the probe is drawn at all.
    func shows(_ probe: PlatformProbe) -> Bool {
        settle()
        return probe.window != nil && !probe.isHidden && probe.bounds.width > 0
    }

    /// SwiftUI may add or move a platform view a turn of the run loop after the layout.
    private func settle() {
        lay()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        lay()
    }

    private func lay() {
        #if os(macOS)
        host.layoutSubtreeIfNeeded()
        #else
        host.layoutIfNeeded()
        #endif
    }
}

#if os(macOS)
typealias PlatformWindow = NSWindow
typealias PlatformView = NSView
typealias PlatformViewController = NSViewController
typealias PlatformProbe = NSView

struct ProbeView: NSViewRepresentable {
    let view: PlatformProbe
    func makeNSView(context: Context) -> PlatformProbe { view }
    func updateNSView(_ view: PlatformProbe, context: Context) {}
}
#else
typealias PlatformWindow = UIWindow
typealias PlatformView = UIView
typealias PlatformViewController = UIViewController
typealias PlatformProbe = UIView

struct ProbeView: UIViewRepresentable {
    let view: PlatformProbe
    func makeUIView(context: Context) -> PlatformProbe { view }
    func updateUIView(_ view: PlatformProbe, context: Context) {}
}
#endif
