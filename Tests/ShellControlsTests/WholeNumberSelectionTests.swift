//
//  WholeNumberSelectionTests.swift
//  On iPad the whole number is selected when editing begins in a field, so that the next digits replace it.
//

#if os(iOS)
import ShellControls
import SwiftUI
import UIKit
import XCTest

nonisolated final class WholeNumberSelectionTests: XCTestCase {
    /// Mutations: without `selectsNumberWhenEditingBegins` the cursor stands behind the number and the selection is empty; without the look at
    /// the focus the words are selected too.
    @MainActor func testTheFieldThatBeginsSelectsItsNumberAndNoOtherDoes() throws {
        let host = UIHostingController(rootView: VStack {
            NumberEntryField(title: "Length", value: 254.7, format: Self.format) { _ in }
            NumberEntryField(title: "Width", value: 31.5, format: Self.format) { _ in }
            TextField("Name", text: .constant("Words"))
        }
        .textFieldStyle(.roundedBorder))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        turn(host)
        let fields = Self.fields(in: host.view)
        let numbers = [254.7, 31.5].map(DecimalEntryFormat(Self.format).format)
        XCTAssertEqual(fields.map(\.text), numbers + ["Words"])
        for field in fields {
            guard field.becomeFirstResponder() else { throw XCTSkip("A test without an app gives no field the keyboard here.") }
            turn(host)
            XCTAssertEqual(field.selectedTextRange.flatMap(field.text(in:)), field.text == "Words" ? "" : field.text)
            // The cursor a person sets afterwards stays.
            field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
            turn(host)
            XCTAssertEqual(field.selectedTextRange?.isEmpty, true)
        }
    }

    private static let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2))

    @MainActor private static func fields(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(fields(in:))
    }

    @MainActor private func turn(_ host: UIViewController) {
        for _ in 0 ..< 5 {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
}
#endif
