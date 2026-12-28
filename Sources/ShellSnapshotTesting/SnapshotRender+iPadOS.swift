// Draws a view for a snapshot on iPad.
//
// UIKit: UIHostingController and UIWindow host the view so that UIKit-backed controls (switches, fields, segments) draw as they
// do on screen; SwiftUI's ImageRenderer leaves those out.
//
// Two ways to draw, by where the test runs. Inside an app the window joins the app's scene and `drawHierarchy` takes what the
// screen would show, blurred and glass grounds included. A package's tests have no app and no scene; there the layers are drawn,
// which leaves out blur, glass and Metal. A test always runs in the same place, so its picture is always drawn the same way.

#if os(iOS)
import SwiftUI
import UIKit

extension Snapshot {
    /// A picture narrower than this has the compact width class, as a narrow iPad window has; a view under test can set its own.
    static let compactBelow: CGFloat = 600

    /// The PNG of `view` drawn at `size` points, 2 pixels per point, on the system background of `appearance`, after `settling` seconds. The text size is
    /// the system's default whatever the Simulator is set to; a test sets another with `.dynamicTypeSize(_:)` on its view.
    public static func render<V: View>(_ view: V, size: CGSize, appearance: SnapshotAppearance, settling: TimeInterval = 0.1) -> Data? {
        let scale: CGFloat = 2
        let root = view
            .frame(width: size.width, height: size.height)
            .background(Color(uiColor: .systemBackground))
            .environment(\.colorScheme, appearance == .dark ? .dark : .light)
        let host = UIHostingController(rootView: root)
        host.safeAreaRegions = []
        host.traitOverrides.userInterfaceStyle = appearance == .dark ? .dark : .light
        host.traitOverrides.horizontalSizeClass = size.width < compactBelow ? .compact : .regular
        host.traitOverrides.verticalSizeClass = .regular
        host.traitOverrides.displayScale = scale
        host.traitOverrides.preferredContentSizeCategory = .large

        let scene = application?.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        // Without a scene only the older initialiser makes a window (deprecated in iOS 26, with no successor for that case).
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
            window.windowScene = nil
        }
        host.view.frame = window.bounds
        // Let SwiftUI apply its updates and UIKit lay out the hosted controls.
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(settling))
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        var isComplete = true
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            if scene == nil {
                host.view.layer.render(in: context.cgContext)
            } else {
                isComplete = host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
            }
        }
        return isComplete ? png : nil
    }

    /// The running app, or nil in a package's tests: `UIApplication.shared` is not optional and stops them.
    private static var application: UIApplication? {
        let shared = NSSelectorFromString("sharedApplication")
        guard UIApplication.responds(to: shared) else { return nil }
        return UIApplication.perform(shared)?.takeUnretainedValue() as? UIApplication
    }
}
#endif
