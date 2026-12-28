//
//  PadFrame.swift
//  Role: the iPad window of both apps: the picture edge to edge, and over it the top row, the tools, the bottom line with its tray, the
//        settings, the library and the zoom buttons. The app gives values and views; where they stand is `PadFrameLayout`'s.
//

import ShellControls
import SwiftUI

/// The iPad frame. One per window, at the window's root: it brings its own `NavigationStack` for the system toolbar.
///
/// ```swift
/// PadFrame(state: frame, document: document, steps: steps, step: $step, stage: stage,
///          sentence: room.sentence, verb: room.verb, undo: room.undo) { context in
///     PadPictureView(context) { zoom in … }.padPictureCorner(context) { ScaleBar(…) }
/// } results: { … } settings: { … } library: { … } export: { Button("Picture…") { … } }
/// ```
///
/// `sentence`, `verb` and `undo` are read inside the views that show them, so a number that follows the finger re-evaluates the bottom line
/// and not the frame.
public struct PadFrame<StepID: Hashable, ToolID: Hashable, Picture: View, ColourKey: View, Notice: View, Results: View, Settings: View,
                       Library: View, Export: View>: View {
    private let state: PadFrameState
    private let content: PadFrameContent<StepID, ToolID>
    private let picture: (PadPictureContext) -> Picture
    private let colourKey: ColourKey
    private let notice: Notice
    private let results: Results
    private let settings: Settings
    private let library: Library
    private let export: Export

    /// - Parameters:
    ///   - state: The window's frame state, owned by the app as `@State`.
    ///   - document: The file in the window; nil before one is open.
    ///   - step: The step on screen.
    ///   - stage: The step's pictures, tools and kind of results.
    ///   - sentence: What the bottom line says.
    ///   - verb: The step's one action, at the end of the bottom line; nil while its result is on screen.
    ///   - picture: One picture's view, laid out at `context.size`.
    ///   - colourKey: The key above the main picture, for a stage with `hasColourKey`; 44 pt high at most.
    ///   - notice: What stands over the free area at its bottom edge: a start view, a wait, an error. Empty for nothing.
    ///   - results: The step's results, for the tray.
    ///   - settings: The step's settings in inspector rows. The frame scrolls them and gives them touch-sized rows.
    ///   - library: The library's content under the frame's own title and Close button. It scrolls by itself.
    ///   - export: The items of the Export menu.
    public init(state: PadFrameState, document: PadDocument?, steps: [PadStep<StepID>], step: Binding<StepID>, stage: PadStage<ToolID>,
                sentence: @autoclosure @escaping () -> PadSentence, verb: @autoclosure @escaping () -> PadVerb? = nil,
                undo: @autoclosure @escaping () -> PadUndo, identifiers: PadIdentifiers = PadIdentifiers(),
                @ViewBuilder picture: @escaping (PadPictureContext) -> Picture,
                @ViewBuilder colourKey: () -> ColourKey = { EmptyView() },
                @ViewBuilder notice: () -> Notice = { EmptyView() },
                @ViewBuilder results: () -> Results = { EmptyView() },
                @ViewBuilder settings: () -> Settings,
                @ViewBuilder library: () -> Library,
                @ViewBuilder export: () -> Export) {
        self.state = state
        self.content = PadFrameContent(document: document, steps: steps, step: step, stage: stage, sentence: sentence, verb: verb, undo: undo,
                                       identifiers: identifiers)
        self.picture = picture
        self.colourKey = colourKey()
        self.notice = notice()
        self.results = results()
        self.settings = settings()
        self.library = library()
        self.export = export()
    }

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The corner the window's own buttons take in a window that does not fill the screen, and the safe area above the library.
    @State private var windowControls = CGSize.zero
    @State private var safeTop: CGFloat = 0

    public var body: some View {
        NavigationStack {
            PadWindow(state: state, content: content, windowControls: windowControls.width, picture: picture, colourKey: colourKey, notice: notice,
                      results: results, settings: settings, export: export)
        }
        .accessibilityHidden(state.isLibraryOpen)
        .overlay {
            ZStack(alignment: .topLeading) {
                if state.isLibraryOpen {
                    PadLibraryDimmer(state: state).transition(.opacity)
                    PadLibraryPanel(state: state, identifiers: content.identifiers, topClearance: max(0, windowControls.height - safeTop), library: library)
                        .transition(.move(edge: .leading))
                }
            }
            .animation(reducesMotion ? nil : .snappy(duration: 0.28), value: state.isLibraryOpen)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { safeTop = $0 }
        .background {
            // Measured where the window begins: the insets are those of a view that reaches under the window's buttons.
            Color.clear
                .onGeometryChange(for: CGSize.self) { proxy in
                    CGSize(width: proxy.containerCornerInsets.topLeading.width, height: proxy.containerCornerInsets.topLeading.height)
                } action: { windowControls = $0 }
                .ignoresSafeArea()
        }
    }
}

/// What the frame is given that is not a view.
struct PadFrameContent<StepID: Hashable, ToolID: Hashable> {
    let document: PadDocument?
    let steps: [PadStep<StepID>]
    let step: Binding<StepID>
    let stage: PadStage<ToolID>
    let sentence: () -> PadSentence
    let verb: () -> PadVerb?
    let undo: () -> PadUndo
    let identifiers: PadIdentifiers
}
