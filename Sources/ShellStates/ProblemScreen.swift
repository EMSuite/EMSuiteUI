//
//  ProblemScreen.swift
//  Role: an error as part of the window, never an alert that must be answered first. `ProblemScreen` fills a pane that has nothing else to
//        show; `problemPanel` lays the same words over data that is still good, at the foot or the head of the pane.
//

import ShellControls
import SwiftUI

public struct ProblemScreen: View {
    private let problem: Problem
    private let answersKeys: Bool
    private let actions: [WayOut: () -> Void]
    @State private var showsDetails: Bool

    /// - Parameters:
    ///   - problem: the error in words.
    ///   - answersKeys: Return takes the next step, Esc closes. On only where the state fills the window: its keys work anywhere in the window,
    ///     and beside a picture they are the tools' keys.
    ///   - actions: what the app can do. A way out without an action here is not shown.
    public init(_ problem: Problem, answersKeys: Bool = false, actions: [WayOut: () -> Void]) {
        self.init(problem, answersKeys: answersKeys, actions: actions, showsDetails: false)
    }

    init(_ problem: Problem, answersKeys: Bool, actions: [WayOut: () -> Void], showsDetails: Bool) {
        self.problem = problem
        self.answersKeys = answersKeys
        self.actions = actions
        _showsDetails = State(initialValue: showsDetails)
    }

    public var body: some View {
        StateColumn { _ in
            ProblemMark().font(.system(size: 40))
        } words: {
            VStack(spacing: 20) {
                StateHeading(title: problem.title, text: problem.reason)
                if !problem.files.isEmpty { ProblemFiles(files: problem.files) }
                StateButtons {
                    ProblemWays(problem: problem, actions: actions, answersKeys: answersKeys)
                }
                if problem.details != nil { details }
            }
        }
        .modifier(SpokenProblem(problem: problem))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state.problem")
    }

    private var details: some View {
        VStack(spacing: 8) {
            Button {
                showsDetails.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(showsDetails ? 90 : 0))
                    Text("Details")
                }
                .foregroundStyle(.secondary)
                .frame(minWidth: StateMetrics.target, minHeight: StateMetrics.target)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsDetails ? "expanded" : "collapsed")
            .accessibilityIdentifier("state.problem.details")
            if showsDetails, let words = problem.details {
                Text(words)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
                CopyDetailsButton(problem: problem)
            }
        }
    }
}

extension View {
    /// Shows `problem` over this view, at its foot, while the data under it stays in use. Taking a way out ends the message; "Show in Finder"
    /// leaves it. Close needs no action of the app's.
    ///
    /// - Parameter bottomInset: what stands at the foot already (the iPad frame's bottom line and its 12 pt).
    public func problemPanel(_ problem: Binding<Problem?>, bottomInset: CGFloat = 0, actions: [WayOut: () -> Void]) -> some View {
        modifier(ProblemPanelModifier(problem: problem, edge: .bottom, inset: bottomInset, actions: actions))
    }

    /// The same at the head of this view, for a window whose pictures have their scale bar, zoom buttons and colour key at the foot.
    ///
    /// - Parameter topInset: what stands at the head already (a pane's header).
    public func problemPanel(_ problem: Binding<Problem?>, topInset: CGFloat, actions: [WayOut: () -> Void]) -> some View {
        modifier(ProblemPanelModifier(problem: problem, edge: .top, inset: topInset, actions: actions))
    }
}

private struct ProblemPanelModifier: ViewModifier {
    @Binding var problem: Problem?
    let edge: VerticalEdge
    let inset: CGFloat
    let actions: [WayOut: () -> Void]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: edge == .top ? .top : .bottom) {
                // The animation is the panel's alone: what changes in the picture at the same moment does not slide.
                ZStack(alignment: edge == .top ? .top : .bottom) {
                    if let shown = problem {
                        ProblemPanel(problem: shown, actions: answers)
                            .padding(12)
                            .padding(edge == .top ? Edge.Set.top : .bottom, inset)
                            .id(shown.id)
                            .transition(reduceMotion ? .opacity : .move(edge: slideEdge).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.25), value: problem?.id)
            }
    }

    private var slideEdge: Edge { edge == .top ? .top : .bottom }

    private var answers: [WayOut: () -> Void] {
        var all = actions
        all[.close] = actions[.close] ?? {}
        return Dictionary(uniqueKeysWithValues: all.map { way, act in
            (way, {
                if way.endsProblem { problem = nil }
                act()
            })
        })
    }
}

/// The words on a plate over a picture. It scrolls where the pane is too short for it.
struct ProblemPanel: View {
    let problem: Problem
    let actions: [WayOut: () -> Void]
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.stateIsOpaque) private var isDrawnOpaque
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Two branches: words on a material are drawn differently from words on a colour. The setting hardly ever changes.
        Group {
            if reducesTransparency || isDrawnOpaque {
                plate.background(StateLook.opaquePanel(colorScheme), in: shape)
            } else {
                plate.background(.regularMaterial, in: shape)
            }
        }
        .overlay { shape.strokeBorder(.separator, lineWidth: 0.5) }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .modifier(SpokenProblem(problem: problem))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state.problemPanel")
    }

    private var plate: some View {
        ViewThatFits(in: .vertical) {
            words
            ScrollView { words }
        }
        .frame(maxWidth: StateMetrics.panelWidth)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: StateMetrics.panelRadius, style: .continuous) }

    private var words: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            ProblemMark().font(.title3)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    FileNameText(problem.title).font(.headline)
                    if !problem.reason.isEmpty {
                        FileNameText(problem.reason).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                if !problem.files.isEmpty { ProblemFiles(files: problem.files) }
                StateButtons(alignment: .leading) {
                    ProblemWays(problem: problem, actions: actions, answersKeys: false, isPanel: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(StateMetrics.panelPadding)
    }
}

// MARK: - Parts

/// The triangle: orange, and the words beside it say the same without the colour. Darker on a light ground, where the system's orange
/// has less than the 3 to 1 a sign needs.
private struct ProblemMark: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(systemName: "exclamationmark.triangle")
            .foregroundStyle(colorScheme == .dark ? Color.orange : Color.orange.mix(with: .black, by: 0.25, in: .device))
            .accessibilityHidden(true)
    }
}

private struct ProblemWays: View {
    let problem: Problem
    let actions: [WayOut: () -> Void]
    let answersKeys: Bool
    /// Over a picture: "Copy Details" is among them, since the panel has no fold for the technical words, and Close always is.
    var isPanel = false

    var body: some View {
        let given = problem.waysOut.filter { actions[$0] != nil }
        let ways = isPanel && !given.contains(.close) ? given + [.close] : given
        ForEach(ways, id: \.self) { way in
            // Closing is a way back, not a next step: never blue.
            let isNextStep = way == ways.first && way != .close
            if isPanel, way == .close { CopyDetailsButton(problem: problem) }
            StateButton(title: way.title, isNextStep: isNextStep) { actions[way]?() }
                .keyboardShortcut(shortcut(way, isNextStep: isNextStep))
                .accessibilityIdentifier("state.problem.\(way.name)")
        }
    }

    private func shortcut(_ way: WayOut, isNextStep: Bool) -> KeyboardShortcut? {
        guard answersKeys else { return nil }
        if way == .close { return .cancelAction }
        return isNextStep ? .defaultAction : nil
    }
}

/// The files one Open refused, each with its own reason. More than four scroll in their own frame, so the buttons stay in sight.
private struct ProblemFiles: View {
    let files: [Problem.File]

    var body: some View {
        if files.count > 4 {
            ScrollView { list }.frame(height: 180)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(files) { file in
                VStack(alignment: .leading, spacing: 2) {
                    FileNameText(file.name).fontWeight(.medium)
                    FileNameText(file.reason).font(.callout).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CopyDetailsButton: View {
    let problem: Problem
    @State private var isCopied = false

    var body: some View {
        StateButton(title: isCopied ? "Copied" : "Copy Details", widest: "Copy Details") {
            Pasteboard.copy(problem.copyText)
            isCopied = true
        }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
        .accessibilityIdentifier("state.problem.copyDetails")
    }
}

/// VoiceOver says a problem when it appears: nothing else tells a person who cannot see the pane change.
private struct SpokenProblem: ViewModifier {
    let problem: Problem

    func body(content: Content) -> some View {
        content.onChange(of: problem.id, initial: true) {
            AccessibilityNotification.Announcement([problem.title, problem.reason].filter { !$0.isEmpty }.joined(separator: ". ")).post()
        }
    }
}
