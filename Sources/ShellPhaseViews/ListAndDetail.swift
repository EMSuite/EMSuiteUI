//
//  ListAndDetail.swift
//  Role: a sheet page's list and what is chosen in it: side by side, or, in an iPad window too narrow for both, one at a time with a
//        way back to the list. By the width there is and not by the size class, which can be compact in a sheet both would fit in.
//        On the Mac the sheet has a least width that holds both, so there it is the two columns.
//

import SwiftUI

struct ListAndDetail<ListContent: View, DetailContent: View>: View {
    /// The least and the ideal widths of a column.
    struct Column { let least: CGFloat; let ideal: CGFloat }

    let listColumn: Column
    let detailColumn: Column
    /// Whether something is chosen: a narrow window shows it in place of the list.
    let hasChoice: Bool
    /// The way back's words, the list's name.
    let listName: String
    let clearChoice: () -> Void
    @ViewBuilder let list: ListContent
    @ViewBuilder let detail: DetailContent

    @Environment(\.dynamicTypeSize) private var textSize
    #if !os(macOS)
    /// VoiceOver on the way back, the first thing in the entry's column.
    @AccessibilityFocusState private var isBackSpoken: Bool
    #endif

    var body: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            list.frame(minWidth: listColumn.least, idealWidth: listColumn.ideal, maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            detail.frame(minWidth: detailColumn.least, idealWidth: detailColumn.ideal, maxWidth: .infinity, maxHeight: .infinity)
        }
        #else
        GeometryReader { proxy in columns(isNarrow: ListWidth.isNarrow(proxy.size.width, textSize: textSize)) }
        #endif
    }

    #if !os(macOS)
    /// One tree for both widths: the detail stays the same view when the window is resized, so an edit in one of its fields is kept; and
    /// the list stays under the detail, unseen, so it is where it was when the person comes back.
    private func columns(isNarrow: Bool) -> some View {
        let layout = isNarrow ? AnyLayout(ZStackLayout()) : AnyLayout(HStackLayout(spacing: 0))
        let listIsCovered = isNarrow && hasChoice
        return layout {
            list.frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(listIsCovered ? 0 : 1)
                .disabled(listIsCovered)
                .accessibilityHidden(listIsCovered)
            if !isNarrow { Rectangle().fill(.separator).frame(width: 1) }
            if !isNarrow || hasChoice {
                VStack(spacing: 0) {
                    if isNarrow {
                        back
                        Divider()
                    }
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        // The chosen row is covered now, so VoiceOver goes on in the entry. Not on a resize, which would take it out of a field.
        .onChange(of: hasChoice) { if isNarrow && hasChoice { isBackSpoken = true } }
    }

    private var back: some View {
        Button(action: clearChoice) {
            Label(listName, systemImage: "chevron.backward").frame(minHeight: 44).contentShape(.rect)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Back to \(listName)")
        .accessibilityIdentifier("listAndDetail.back")
        .accessibilityFocused($isBackSpoken)
    }
    #endif
}

extension View {
    /// For a page of a few words in the middle: at iPad's accessibility text sizes they can be higher than the page, which then scrolls.
    func scrollsAtLargestText() -> some View { modifier(ScrollsAtLargestText()) }
}

private struct ScrollsAtLargestText: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        if textSize.isAccessibilitySize {
            GeometryReader { page in
                ScrollView {
                    content.frame(maxWidth: .infinity, minHeight: page.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            content
        }
    }
}

enum ListWidth {
    /// Below this the two columns of either page, or the search field and its button, do not fit side by side. The Mac sheet's least width.
    nonisolated static let twoColumns: CGFloat = 600

    /// The accessibility text sizes need the whole width for one column.
    nonisolated static func isNarrow(_ width: CGFloat, textSize: DynamicTypeSize) -> Bool {
        width < twoColumns || textSize.isAccessibilitySize
    }

    /// Whether iPad's page picker, search field and switch fit side by side with the field's prompt whole: the first and the last keep
    /// their widths, so the field would be left with a few letters.
    nonisolated static func searchFitsInARow(_ width: CGFloat, textSize: DynamicTypeSize) -> Bool {
        !textSize.isAccessibilitySize && width >= (textSize > .large ? 860 : 720)
    }
}
