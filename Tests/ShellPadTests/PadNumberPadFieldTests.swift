//
//  PadNumberPadFieldTests.swift
//  The number pad with a real text field: the frame's fields get it in the keyboard's place, its keys reach the value, and other fields keep
//  the system's keyboard. iPad only.
//

#if os(iOS)
import ShellControls
import SwiftUI
import UIKit
import XCTest
@testable import ShellPad

nonisolated final class PadNumberPadFieldTests: XCTestCase {
    /// Mutations: without the empty `inputView` the keyboard rises; without `insertText` SwiftUI never hears of the text and commits nothing.
    @MainActor func testTheKeysReachTheValueOfAFieldInTheFrame() throws {
        let pad = PadNumberPad()
        var committed: Double?
        let window = show(ZStack {
            NumberEntryField(title: "Length", value: 254.7, format: .number.precision(.fractionLength(0 ... 2)), allowsNegative: false) { committed = $0 }
                .frame(width: 120, height: 44)
                .environment(\.numberPadIsThere, true)
            layer(pad)
        })
        defer { window.isHidden = true }
        let field = try XCTUnwrap(Self.field(in: window))
        XCTAssertEqual(field.keyboardType, .decimalPad)
        guard field.becomeFirstResponder() else { throw XCTSkip("A test without an app gives no field the keyboard here.") }
        turn(window)
        XCTAssertNotNil(field.inputView)
        XCTAssertEqual(pad.field?.keys, PadNumberKeys())
        XCTAssertEqual(pad.field?.rect.width ?? 0, field.bounds.width, accuracy: 1)
        for key in [.digit(1), .digit(0), .separator, .digit(5), .digit(3), .delete] as [PadNumberKey] {
            pad.press(key)
            turn(window)
        }
        XCTAssertEqual(field.text, "10\(Locale.autoupdatingCurrent.decimalSeparator ?? ".")5")
        pad.press(.done)
        turn(window)
        XCTAssertNil(pad.field)
        XCTAssertFalse(field.isFirstResponder)
        XCTAssertEqual(committed, 10.5)
    }

    /// Without a first responder: the pad comes for a number field of the frame, with its keys, and goes with it.
    @MainActor func testANumberFieldOfTheFrameGetsThePadBesideIt() throws {
        let pad = PadNumberPad()
        let window = show(ZStack {
            TextField("Length", text: .constant("5")).keyboardType(.numbersAndPunctuation).frame(width: 120, height: 44)
            layer(pad)
        })
        defer { window.isHidden = true }
        let field = try XCTUnwrap(Self.field(in: window))
        // A finger goes down, before any editing: no keyboard may begin to rise. Mutation: without the watcher's recognizer there is none.
        XCTAssertNil(field.inputView)
        let touch = try XCTUnwrap(sequence(first: field as UIView, next: \.superview).flatMap { $0.gestureRecognizers ?? [] }
            .compactMap { $0 as? PadTouchDown.Recognizer }.first)
        touch.touched?()
        XCTAssertNotNil(field.inputView)
        XCTAssertNil(pad.field)
        NotificationCenter.default.post(name: UITextField.textDidBeginEditingNotification, object: field)
        XCTAssertFalse(field.allowsNumberPadPopover)
        XCTAssertEqual(pad.field?.keys, PadNumberKeys(hasMinus: true))
        NotificationCenter.default.post(name: UITextField.textDidEndEditingNotification, object: field)
        XCTAssertNil(pad.field)
    }

    /// The tray closes, or the panel makes room for it, while its field is edited: the pad goes, and the editing ends once.
    @MainActor func testThePadGoesWithTheGlassThatHoldsItsField() throws {
        let window = show(TextField("Length", text: .constant("5")).keyboardType(.decimalPad).frame(width: 120, height: 44))
        defer { window.isHidden = true }
        let field = try XCTUnwrap(Self.field(in: window)), all = CGRect(x: 0, y: 0, width: 1000, height: 700)
        for (glass, ground) in [(PadNumberPad.Glass(trayBody: all), .tray), (PadNumberPad.Glass(panel: all), .panel)] as [(PadNumberPad.Glass, PadNumberPad.Ground)] {
            let pad = PadNumberPad(), hadKeyboard = field.becomeFirstResponder()
            pad.glassChanged(to: glass)
            pad.begin(field, keys: PadNumberKeys(), in: window)
            XCTAssertEqual(pad.field?.ground, ground)
            XCTAssertEqual(pad.trayBody > 0, ground == .tray)
            pad.glassChanged(to: PadNumberPad.Glass())
            XCTAssertNil(pad.field)
            XCTAssertEqual(pad.trayBody, 0)
            if hadKeyboard { XCTAssertFalse(field.isFirstResponder) }
        }
    }

    /// Outside the frame a number field keeps the keyboard it had.
    @MainActor func testANumberFieldElsewhereAsksForNoPad() throws {
        let window = show(NumberEntryField(title: "Length", value: 254.7, format: .number) { _ in })
        defer { window.isHidden = true }
        XCTAssertEqual(try XCTUnwrap(Self.field(in: window)).keyboardType, .default)
    }

    /// The field of another screen, and one for words, keep the keyboard.
    @MainActor func testOnlyANumberFieldOfTheFrameGetsThePad() throws {
        let pad = PadNumberPad()
        let window = show(ZStack {
            TextField("Name", text: .constant("Words"))
            layer(pad)
        })
        let other = show(TextField("Length", text: .constant("5")).keyboardType(.decimalPad))
        defer { window.isHidden = true; other.isHidden = true }
        for field in try [XCTUnwrap(Self.field(in: window)), XCTUnwrap(Self.field(in: other))] {
            NotificationCenter.default.post(name: UITextField.textDidBeginEditingNotification, object: field)
            XCTAssertNil(field.inputView)
            XCTAssertNil(pad.field)
        }
    }

    @MainActor private func layer(_ pad: PadNumberPad) -> some View {
        PadNumberPadLayer(layout: PadFrameLayout(PadFrameLayout.Input(window: CGSize(width: 1000, height: 700))), safeTop: 0, identifiers: PadIdentifiers(),
                          trayBody: .constant(0), scrolling: PadScrolling(), pad: pad)
    }

    @MainActor private func show(_ view: some View) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 700))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        turn(window)
        return window
    }

    @MainActor private static func field(in view: UIView) -> UITextField? {
        (view as? UITextField) ?? view.subviews.lazy.compactMap(field(in:)).first
    }

    @MainActor private func turn(_ window: UIWindow) {
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
}
#endif
