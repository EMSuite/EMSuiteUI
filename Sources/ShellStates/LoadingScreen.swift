//
//  LoadingScreen.swift
//  Role: a pane while its file opens or its first result is calculated: what is happening, how far it is, how long it still takes, and Stop.
//        A wait shorter than the blink of an eye shows nothing, so opening a small file does not flash.
//

import SwiftUI

public struct LoadingScreen: View {
    private let title: String
    private let stage: String?
    private let progress: WaitProgress?
    private let preview: Image?
    private let drawing: StateDrawing
    private let wordsInFrame: Bool
    private let answersKeys: Bool
    private let stop: (() -> Void)?
    @Environment(\.locale) private var locale
    /// Set by tests: the moment to show, at once.
    private let moment: Date?

    /// - Parameters:
    ///   - title: "Opening scan.h5".
    ///   - stage: what is done now ("Reading the patterns").
    ///   - progress: nil while nothing is counted: the wait then has a spinner and no bar.
    ///   - preview: the file's own small picture, shown soft where the real one will stand.
    ///   - drawing: stands there when the file has no preview.
    ///   - wordsInFrame: the words, the bar and Stop are in the iPad frame's bottom line (`StateLine(waiting:stage:reading:)`); the pane shows
    ///     the picture alone.
    ///   - answersKeys: Esc stops. On only where the state fills the window: the keys reach it from anywhere in the window,
    ///     and beside a picture they are the tools' keys.
    ///   - stop: ends the work. Leave it out only for work that cannot be stopped.
    public init(_ title: String, stage: String? = nil, progress: WaitProgress? = nil, preview: Image? = nil, drawing: StateDrawing = .image,
                wordsInFrame: Bool = false, answersKeys: Bool = false, stop: (() -> Void)?) {
        self.init(title, stage: stage, progress: progress, preview: preview, drawing: drawing, wordsInFrame: wordsInFrame,
                  answersKeys: answersKeys, stop: stop, moment: nil)
    }

    init(_ title: String, stage: String?, progress: WaitProgress?, preview: Image?, drawing: StateDrawing, wordsInFrame: Bool,
         answersKeys: Bool, stop: (() -> Void)?, moment: Date?) {
        self.title = title
        self.stage = stage
        self.progress = progress
        self.preview = preview
        self.drawing = drawing
        self.wordsInFrame = wordsInFrame
        self.answersKeys = answersKeys
        self.stop = stop
        self.moment = moment
        _isShown = State(initialValue: moment != nil)
    }

    private static let delay: Duration = .milliseconds(400)
    @State private var isShown: Bool
    @State private var appearedAt = Date.now

    public var body: some View {
        // Once a second even if the work reports nothing: the time left and "nothing new for 20 seconds" are about the clock.
        TimelineView(.periodic(from: progress?.startedAt ?? appearedAt, by: 1)) { tick in
            // Between two ticks the body runs again with each report, and the tick's date is then in the past.
            let reading = progress?.reading(at: moment ?? max(tick.date, .now), locale: locale)
            if wordsInFrame {
                art(fraction: reading?.fraction)
            } else {
                StateColumn { width in
                    drawingOrPreview(fraction: reading?.fraction).frame(width: width)
                } words: {
                    words(reading)
                }
            }
        }
        .opacity(isShown ? 1 : 0)
        .task {
            guard !isShown else { return }
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { isShown = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state.loading")
    }

    // MARK: The picture

    @ViewBuilder private func drawingOrPreview(fraction: Double?) -> some View {
        if let preview {
            preview
                .resizable()
                .scaledToFit()
                .blur(radius: 7)
                .opacity(0.55)
                .accessibilityHidden(true)
        } else {
            StateDrawingView(drawing, filled: fraction)
        }
    }

    /// Alone in the pane: a preview as large as the picture will be, a drawing at its own size.
    private func art(fraction: Double?) -> some View {
        GeometryReader { pane in
            drawingOrPreview(fraction: fraction)
                .frame(maxWidth: preview == nil ? StateMetrics.drawingWidth(inPane: pane.size.width) : .infinity)
                .padding(StateMetrics.margin)
                .frame(width: pane.size.width, height: pane.size.height)
        }
    }

    // MARK: The words

    private func words(_ reading: WaitReading?) -> some View {
        VStack(spacing: 18) {
            StateHeading(title: title, text: stage)
            measure(reading)
            if let stop {
                StateButton(title: "Stop", perform: stop)
                    .keyboardShortcut(answersKeys ? .cancelAction : nil)
                    .accessibilityIdentifier("state.loading.stop")
            }
        }
    }

    private func measure(_ reading: WaitReading?) -> some View {
        VStack(spacing: 9) {
            if let fraction = reading?.fraction {
                StateBar(fraction: fraction)
            } else {
                ProgressView().controlSize(.small)
            }
            if let reading, reading.amount != nil || reading.time != nil {
                numbers(reading)
            }
        }
        .frame(maxWidth: StateMetrics.barWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(Self.spoken(reading))
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// The amount at the left and the time at the right end of the bar; centred under one another in large type and where there is no bar.
    private func numbers(_ reading: WaitReading) -> some View {
        ViewThatFits(in: .horizontal) {
            if reading.fraction != nil {
                HStack(spacing: 12) {
                    Text(reading.amount ?? "")
                    Spacer(minLength: 0)
                    Text(reading.time ?? "")
                }
                .lineLimit(1)
            }
            VStack(spacing: 2) {
                if let amount = reading.amount { Text(amount) }
                if let time = reading.time { Text(time) }
            }
            .multilineTextAlignment(.center)
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    static func spoken(_ reading: WaitReading?) -> String {
        guard let reading else { return "Working" }
        let parts = [reading.fraction.map(StateWords.spokenPercent) ?? reading.amount, reading.time].compactMap(\.self)
        return parts.isEmpty ? "Working" : parts.joined(separator: ", ")
    }
}
