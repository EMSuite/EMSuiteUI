//
//  EDXRoomStates.swift
//  Role: the EDS room while a file opens and before there is one: the suite's shared screens (ShellStates) with this room's words. `EDXRoom`
//        shows them by itself; a window built from the parts puts them where the picture will stand.
//

import ShellEDXModel
import ShellStates
import SwiftUI

/// The file on its way: its name, how far the read is, about how long it still takes, and Stop, which leaves what was open.
public struct EDXOpeningScreen: View {
    private let session: EDXSession
    private let wordsInFrame: Bool

    /// `wordsInFrame`: the window's own line says the words (`EDXRoomState.sentence(for:)`), so only the drawing stands here. That line then
    /// needs a Stop too (`EDXSession.stop()`); Esc works either way, `edxRoomLife` answers it.
    public init(session: EDXSession, wordsInFrame: Bool = false) { self.session = session; self.wordsInFrame = wordsInFrame }

    public var body: some View {
        if let opening = session.opening {
            // The rate belongs to one read: the next file starts its own.
            EDXOpeningProgress(session: session, opening: opening, wordsInFrame: wordsInFrame).id(opening)
        }
    }
}

private struct EDXOpeningProgress: View {
    let session: EDXSession
    let opening: EDXSession.Opening
    let wordsInFrame: Bool
    @State private var progress: WaitProgress

    init(session: EDXSession, opening: EDXSession.Opening, wordsInFrame: Bool) {
        self.session = session; self.opening = opening; self.wordsInFrame = wordsInFrame
        _progress = State(initialValue: WaitProgress(.share, startedAt: opening.since))
    }

    var body: some View {
        LoadingScreen(EDXRoomFormat.openingTitle(opening), progress: progress, drawing: .map, wordsInFrame: wordsInFrame) { session.stop() }
            .onChange(of: session.openProgress, initial: true) { _, done in progress.advance(to: done) }
    }
}

/// The room without a file: which files it reads, and the one button that opens one.
public struct EDXEmptyScreen: View {
    private let state: EDXRoomState
    private let openExtensions: [String]

    public init(state: EDXRoomState, openExtensions: [String]) { self.state = state; self.openExtensions = openExtensions }

    public var body: some View {
        EmptyScreen(EDXRoomFormat.emptyTitle, text: EDXRoomFormat.openPrompt(extensions: openExtensions), drawing: .map,
                    action: StateAction("Open Spectrum Image…") { state.requestImport() })
    }
}
