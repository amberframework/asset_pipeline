import SwiftUI

/// Both editions render the same checklist. Presentation receives a read-only snapshot.
protocol TrailPresentation {
    #if os(macOS)
    associatedtype PrimaryStyle: ViewModifier
    func primaryStyle(for title: String) -> PrimaryStyle
    #endif
    associatedtype Artwork: View
    associatedtype ReviewTools: View
    var edition: String { get }
    @ViewBuilder func artwork(for pack: Pack) -> Artwork
    @ViewBuilder func reviewTools(for pack: Pack) -> ReviewTools
}

#if os(macOS)
struct TrailPrimaryStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(APSKBrandProminentButtonStyle(tint: AssetPipelineTokens.Color.success))
    }
}

extension TrailPresentation {
    func primaryStyle(for title: String) -> TrailPrimaryStyle { TrailPrimaryStyle() }
}
#endif

struct OpenTrail: TrailPresentation {
    let edition = "Open source"
    func artwork(for pack: Pack) -> some View { Ridge() }
    func reviewTools(for pack: Pack) -> some View { EmptyView() }
}

struct TrailView<Presentation: TrailPresentation>: View {
    @Binding var pack: Pack
    let presentation: Presentation
    @Environment(\.colorScheme) private var scheme
    private typealias Space = AssetPipelineTokens.Spacing
    private typealias Palette = AssetPipelineTokens.Color

    private var accent: Color {
        scheme == .dark ? Palette.Dark.success : Palette.success
    }

    var body: some View {
        GeometryReader { frame in
            let compact = frame.size.width < 700
            ScrollView {
                let layout = compact
                    ? AnyLayout(VStackLayout(spacing: Space.x5))
                    : AnyLayout(HStackLayout(spacing: Space.x8))
                layout {
                    trip
                        .frame(width: compact ? nil : frame.size.width * 0.38,
                               height: compact ? 224 : max(420, frame.size.height - Space.x12))
                    VStack(alignment: .leading, spacing: Space.x4) {
                        HStack {
                            Label("Trail Pack", systemImage: "backpack.fill").bold()
                            Spacer()
                            Text(presentation.edition).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Divider()
                        if pack.reviewing { review } else { checklist }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(compact ? Space.x4 : Space.x6)
            }
            .background(scheme == .dark ? Palette.Dark.surfaceCanvas : Palette.surfaceCanvas)
        }
    }

    private var trip: some View {
        ZStack(alignment: .bottomLeading) {
            presentation.artwork(for: pack)
            LinearGradient(colors: [.clear, .black.opacity(0.56)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: Space.x2) {
                Text(Pack.destination).font(.system(.largeTitle, design: .serif).bold())
                Label("4.2 mi loop  ·  2 hr", systemImage: "figure.hiking").font(.headline)
            }
            .foregroundStyle(.white)
            .padding(Space.x5)
        }
        .clipShape(RoundedRectangle(cornerRadius: AssetPipelineTokens.Radius.x2l,
                                    style: APSKCornerShape.style))
    }

    private var checklist: some View {
        Group {
            HStack(alignment: .firstTextBaseline) {
                Text("Packing list").font(.title.bold())
                Spacer()
                Text("\(pack.packed.count) of \(Pack.Item.allCases.count)")
                    .font(.headline.monospacedDigit()).foregroundStyle(accent)
            }
            ProgressView(value: pack.progress).tint(accent).accessibilityLabel("Packed")
            VStack(spacing: 0) {
                ForEach(Pack.Item.allCases) { item in
                    Toggle(isOn: Binding(
                        get: { pack.packed.contains(item) },
                        set: { pack.set(item, packed: $0) }
                    )) {
                        HStack {
                            Label(item.title, systemImage: item.symbol)
                            Spacer()
                            if !pack.packed.contains(item) {
                                Text("Still needed").font(.callout.bold()).foregroundStyle(accent)
                            }
                        }
                    }
                    .accessibilityLabel(item.title)
                    .toggleStyle(.switch)
                    .tint(accent)
                    .frame(minHeight: AssetPipelineTokens.touchTargetMinimumPoints)
                    if item != .water { Divider() }
                }
            }
            primaryButton("Review trip") { pack.review() }
                .disabled(!pack.complete)
        }
    }

    private var review: some View {
        Group {
            Label("Ready to go", systemImage: "checkmark.circle.fill")
                .font(.title.bold()).foregroundStyle(accent)
            Text("All four items packed for \(Pack.destination).")
            VStack(alignment: .leading, spacing: Space.x3) {
                ForEach(Pack.Item.allCases) { item in
                    Label(item.title, systemImage: "checkmark").foregroundStyle(accent)
                }
            }
            presentation.reviewTools(for: pack)
            primaryButton("Edit list") { pack.edit() }
            Button("Restart demo") { pack = Pack() }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        #if os(macOS)
        .modifier(presentation.primaryStyle(for: title))
        .keyboardShortcut(.defaultAction)
        #else
        .buttonStyle(.borderedProminent).tint(Palette.success).controlSize(.large)
        #endif
    }
}
