//
//  PadStillPictureTests.swift
//  Plan item 2.26: in the running iPad frame nothing but a press moves the picture. `PadFrameLayoutTests` has the rules as numbers; this
//  one lays the whole window out and looks where the app's picture view stands. iPad only, as the frame's own top row is.
//

#if os(iOS)
import Observation
import ShellControls
@testable import ShellPad
import SwiftUI
import UIKit
import XCTest

nonisolated final class PadStillPictureTests: XCTestCase {
    /// 13 inch lying and upright, 11 inch lying and upright, and two narrow windows beside another app.
    @MainActor private static let windows = [CGSize(width: 1376, height: 1032), CGSize(width: 1032, height: 1376), CGSize(width: 1210, height: 834),
                                             CGSize(width: 834, height: 1210), CGSize(width: 507, height: 1032), CGSize(width: 375, height: 1032)]

    /// Mutations: `PadFrameLayout` measures the free area to the line as it is -> red in every window; `PadWindow` counts the row of the verb
    /// that is there now, not of the one the step opened with -> red at 375 points.
    @MainActor func testWordsVerbsAndRowsLeaveThePictureWhereItIs() {
        for window in Self.windows {
            for hasVerb in [false, true] {
                for isTrayOpen in [false, true] {
                    let room = Room(hasVerb: hasVerb)
                    let state = PadFrameState()
                    state.setTray(open: isTrayOpen, in: PadSituation(window: window, hasResults: true))
                    let stage = Stage(room: room, state: state, window: window)
                    let place = "\(Int(window.width)) x \(Int(window.height)), verb \(hasVerb), tray \(isTrayOpen)"
                    let resting = stage.picture()
                    XCTAssertGreaterThan(resting.width, 100, place)

                    room.sentence = PadSentence(.working(0.4), "Finding particles", detail: "812 so far")
                    room.verb = PadVerb("Stop") {}
                    XCTAssertEqual(stage.picture(), resting, "a run, \(place)")
                    room.verb = nil
                    XCTAssertEqual(stage.picture(), resting, "no verb, \(place)")
                    room.rows = 40
                    XCTAssertEqual(stage.picture(), resting, "a table that fills, \(place)")
                    let before = room.clear
                    room.sentence = Self.long
                    XCTAssertEqual(stage.picture(), resting, "a long sentence, \(place)")
                    // Beside an open tray the line may take its rows from the table instead.
                    if window.width < 400, !isTrayOpen {
                        XCTAssertLessThan(room.clear.maxY, before.maxY, "the sentence did grow over the picture, \(place)")
                    }
                }
            }
        }
    }

    /// The probe can see a movement: the tray a person opens takes its height from the picture.
    @MainActor func testTheTrayAPersonOpensMovesThePicture() {
        let window = CGSize(width: 1376, height: 1032)
        let state = PadFrameState()
        let stage = Stage(room: Room(hasVerb: false), state: state, window: window)
        let resting = stage.picture()
        state.setTray(open: true, in: PadSituation(window: window, hasResults: true))
        let open = stage.picture()
        XCTAssertLessThan(open.height, resting.height)
        state.setTray(open: false, in: PadSituation(window: window, hasResults: true))
        XCTAssertEqual(stage.picture(), resting, "closed again, the picture is back where it was")
    }

    private static let long = PadSentence(.check, "Strain −0.86 % against the silicon on the right",
                                          detail: "The reference area has only 12 points and lies near the edge of the scan, so the zero of the strain "
                                              + "is less certain than its precision. Choose a larger area far from the interface and run it again.")
}

/// What a room of an app tells the frame, and what the frame tells its picture.
@MainActor @Observable private final class Room {
    var sentence = PadSentence(.result, "Distance 25.3 nm", detail: "Mean 14.0 nm")
    var verb: PadVerb?
    var rows = 4
    /// The part of the picture no glass covers, as last handed to the picture.
    @ObservationIgnored var clear = CGRect.zero

    init(hasVerb: Bool) { verb = hasVerb ? PadVerb("Find Particles") {} : nil }
}

private struct RoomWindow: View {
    let room: Room
    let state: PadFrameState
    let probe: UIView
    @State private var step = "Measure"
    @State private var zoom = PaneZoomModel()

    var body: some View {
        PadFrame(state: state, document: PadDocument(name: "Drawn", detail: "2048 × 2048"), steps: [PadStep(id: "Measure", title: "Measure")],
                 step: $step,
                 stage: PadStage(panes: [PadPane(id: "image", name: "Image", size: CGSize(width: 2048, height: 2048), zoom: zoom)], results: .fitting),
                 sentence: room.sentence, verb: room.verb, undo: PadUndo(canUndo: false, canRedo: false, undo: {}, redo: {})) { context in
            picture(context)
        } results: {
            VStack(spacing: 0) {
                ForEach(0 ..< room.rows, id: \.self) { Text("Distance \($0)").frame(maxWidth: .infinity, minHeight: 44) }
            }
        } settings: {
            Text("Automatic")
        } export: {
            Button("Picture…") {}
        }
        .dynamicTypeSize(.large)
        .transaction {
            $0.animation = nil
            $0.disablesAnimations = true
        }
    }

    private func picture(_ context: PadPictureContext) -> some View {
        room.clear = context.clear
        return PadPictureView(context) { _ in
            Probe(view: probe).frame(width: context.fit.width, height: context.fit.height)
        }
    }
}

private struct Probe: UIViewRepresentable {
    let view: UIView

    func makeUIView(context _: Context) -> UIView { view }
    func updateUIView(_: UIView, context _: Context) {}
}

/// The frame in a window that is never on a screen.
@MainActor private final class Stage {
    private let probe = UIView()
    private let window: UIWindow
    private let host: UIViewController

    init(room: Room, state: PadFrameState, window size: CGSize) {
        host = UIHostingController(rootView: RoomWindow(room: room, state: state, probe: probe))
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = window.bounds
    }

    /// Where the picture stands, whole points. The line and the tray measure themselves and are laid out again after it, so this takes four
    /// turns of the run loop at least, and goes on until three readings in a row agree.
    func picture() -> CGRect {
        var last = CGRect.null, agreeing = 0
        for turn in 1 ... 100 {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            host.view.layoutIfNeeded()
            let now = probe.convert(probe.bounds, to: window).integralPoints
            agreeing = now == last ? agreeing + 1 : 0
            last = now
            if turn >= 4, agreeing >= 2 { return now }
        }
        XCTFail("the picture never stood still, last at \(last)")
        return last
    }
}

private nonisolated extension CGRect {
    var integralPoints: CGRect { CGRect(x: minX.rounded(), y: minY.rounded(), width: width.rounded(), height: height.rounded()) }
}
#endif
