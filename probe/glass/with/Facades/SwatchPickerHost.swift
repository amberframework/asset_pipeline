// SwatchPickerHost — the palette a `UI::ColorSwatchPicker` draws on macOS.
//
// The swatch names are the picker's options and its colors arrive resolved
// for the current appearance (PickerOverrides `swatchColors`), so nothing
// here reads a theme. Every look but the row opens the palette in a
// popover, which keeps the chosen swatch visible inside a form row.

import SwiftUI
import Foundation

#if os(macOS)
import AppKit

struct SwatchPickerHost: View {
    enum Appearance: String {
        case swatchButton = "swatch_button"
        case swatchRow = "swatch_row"
        case namedPopup = "named_popup"
        case bezelLamp = "bezel_lamp"
    }

    struct Item {
        let name: String
        let color: NSColor
    }

    @ObservedObject var storage: IntStorage
    let appearance: Appearance
    let items: [Item]
    let selectionRing: NSColor
    /// Whether the named popup's palette is open. A reference the host
    /// owns, as main's facades hold their state (`@ObservedObject`), so the
    /// facade builds with the Command Line Tools SDK, where `@State` is a
    /// macro whose plugin ships only with Xcode.
    @ObservedObject var palette = SwatchPaletteState()

    /// The chosen swatch; nil when the selected index is outside the palette.
    var selected: Item? {
        guard storage.value >= 0 && storage.value < items.count else { return nil }
        return items[storage.value]
    }

    /// Chooses the swatch at *index*: writes it through the picker's storage
    /// (which calls Crystal) and closes the palette. An index outside the
    /// palette changes nothing. Returns whether it chose.
    @discardableResult
    func choose(_ index: Int) -> Bool {
        guard index >= 0 && index < items.count else { return false }
        storage.binding.wrappedValue = index
        palette.isPresented = false
        return true
    }

    var body: some View {
        switch appearance {
        case .swatchRow:
            HStack(spacing: 9) {
                ForEach(items.indices, id: \.self) { index in
                    swatchButton(index: index)
                }
            }
            .accessibilityElement(children: .contain)
        case .namedPopup:
            paletteButton {
                HStack(spacing: 7) {
                    Text(selected?.name ?? "Choose color")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
            }
        case .bezelLamp:
            paletteButton {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .separatorColor).opacity(0.72))
                        .frame(width: 28, height: 28)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(nsColor: selected?.color ?? .clear))
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.3), lineWidth: 1))
                }
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            }
        case .swatchButton:
            paletteButton {
                HStack(spacing: 7) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: selected?.color ?? .clear))
                        .frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(0.22), lineWidth: 1))
                        .accessibilityHidden(true)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    Image(systemName: "eyedropper").font(.system(size: 11))
                }
                .fixedSize(horizontal: true, vertical: true)
            }
        }
    }

    private func paletteButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        Button {
            palette.isPresented = true
        } label: {
            label()
                .fixedSize(horizontal: true, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityLabel("Choose color, \(selected?.name ?? "none selected")")
        .popover(isPresented: $palette.isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(items.indices, id: \.self) { index in
                    Button {
                        choose(index)
                    } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(nsColor: items[index].color))
                                .frame(width: 16, height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(0.22), lineWidth: 1))
                            Text(items[index].name)
                            Spacer(minLength: 12)
                            if index == storage.value { Image(systemName: "checkmark") }
                        }
                        .contentShape(Rectangle())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(items[index].name)
                    .accessibilityAddTraits(index == storage.value ? .isSelected : [])
                }
            }
            .padding(6)
            .frame(minWidth: 150)
        }
    }

    private func swatchButton(index: Int) -> some View {
        let isChosen = index == storage.value
        return Button {
            choose(index)
        } label: {
            Circle().fill(Color(nsColor: items[index].color))
                .frame(width: 21, height: 21)
                .overlay(Circle().stroke(isChosen ? Color(nsColor: selectionRing) : Color.primary.opacity(0.2),
                                         lineWidth: isChosen ? 2 : 1))
                .padding(2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(items[index].name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The swatch picker's open-palette flag (`SwatchPickerHost.palette`).
final class SwatchPaletteState: ObservableObject {
    @Published var isPresented = false
}
#endif
