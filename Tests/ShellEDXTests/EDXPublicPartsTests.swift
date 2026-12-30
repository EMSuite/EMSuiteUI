//
//  EDXPublicPartsTests.swift
//  Role: the EDS room's parts put together as an app does it, without `@testable`: an internal part or initializer does not
//        compile here (EMSuiteUI#385). One that is `package` still does, since these tests are in the package.
//

import ShellEDXModel
import ShellSpectroscopy
import SwiftUI
import XCTest

private struct Window: View {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions

    var body: some View {
        let sentence = state.sentence(for: session)
        VStack {
            EDXMixElements(session: session, state: state)
            EDXMixPicture(session: session, state: state, actions: actions)
            EDXSpectrumPicture(session: session, state: state, showsHeader: false)
            Button(state.reading(in: session) ?? "") { state.clearReading() }
            Button("Zoom In") { state.zoomSpectrum(.zoomIn, in: session) }
            Button("Whole Spectrum") { state.showWholeSpectrum() }
            Text(sentence.title)
            if let detail = sentence.detail { Text(detail) }
            if sentence.status == .working { ProgressView() }
            EDXResults(session: session)
            EDXRoomSettings(session: session, state: state, actions: actions)
        }
        .edxRoomLife(session: session, state: state, actions: actions, openExtensions: ["emd"])
    }
}

nonisolated final class EDXPublicPartsTests: XCTestCase {
    @MainActor func testAWindowOfTheAppsOwnTakesTheParts() {
        let session = EDXSession(host: .test), state = EDXRoomState()
        let window = Window(session: session, state: state, actions: EDXRoomActions(report: { _ in }, present: { _ in }))
        _ = window.body
        XCTAssertNil(state.reading(in: session))
        XCTAssertEqual(state.sentence(for: session).title, "Open a spectrum image")
        XCTAssertEqual(state.sentence(for: session).status, .empty)
    }
}
