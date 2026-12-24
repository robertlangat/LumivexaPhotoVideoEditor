import SwiftUI

/// Gradient slider with a centre-origin fill for two-way ranges. Double-tap the title to reset.
struct EditSlider: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...100
    var defaultValue = 0.0
    var format: (Double) -> String = { "\(Int($0.rounded()))" }
    var onEnd: () -> Void = {}
    @State private var lastStep = Int.min

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                if abs(value - defaultValue) > 0.0001 {
                    Button { value = defaultValue; onEnd(); Haptics.tap() } label: { Image(systemName: "arrow.counterclockwise").font(.caption.bold()) }
                        .accessibilityLabel("Reset \(title)")
                }
                Text(format(value)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 40, alignment: .trailing)
            }
            GeometryReader { g in
                let w = g.size.width - 26, span = range.upperBound - range.lowerBound
                let origin = range.lowerBound < 0 ? 0 : range.lowerBound   // two-way sliders fill from the middle
                let x = (value - range.lowerBound) / span * w, zero = (origin - range.lowerBound) / span * w
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12)).frame(height: 5).padding(.horizontal, 13)
                    Capsule().fill(Theme.brand).frame(width: abs(x - zero), height: 5).offset(x: min(x, zero) + 13)
                    Circle().fill(.white).frame(width: 26, height: 26).shadow(color: .black.opacity(0.28), radius: 4, y: 1)
                        .overlay(Circle().fill(Theme.brand).frame(width: 9, height: 9)).offset(x: x)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    var v = range.lowerBound + min(max((d.location.x - 13) / max(w, 1), 0), 1) * span
                    if abs(v - defaultValue) < span * 0.012 { v = defaultValue }
                    let step = Int(v / span * 10); if step != lastStep { lastStep = step; if v == defaultValue || v == range.lowerBound || v == range.upperBound { Haptics.select() } }
                    value = v
                }.onEnded { _ in onEnd() })
            }.frame(height: 30)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(format(value)).accessibilityIdentifier("slider-\(title)")
        .accessibilityAdjustableAction { d in let s = (range.upperBound - range.lowerBound) / 20; value = min(max(value + (d == .increment ? s : -s), range.lowerBound), range.upperBound); onEnd() }
    }
}

struct ToolButton: View {
    let title: String, symbol: String
    var active = false, marked = false
    var action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(width: 46, height: 40)
                    .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .background(active ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.07)), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                    .overlay(alignment: .topTrailing) { if marked { Circle().fill(Theme.cyan).frame(width: 7, height: 7).padding(5) } }
                Text(title).font(.caption2.weight(active ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(width: 66)
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("tool-\(title)")
    }
}

struct Chip: View {
    let title: String; var active = false; var action: () -> Void
    var body: some View {
        Button { Haptics.select(); action() } label: {
            Text(title).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 34)
                .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(active ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("chip-\(title)")
    }
}

struct GradientButton: View {
    let title: LocalizedStringKey; var symbol: String?; var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button { Haptics.firm(); action() } label: {
            HStack(spacing: 8) { if let symbol { Image(systemName: symbol) }; Text(title) }
                .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52).background(Theme.brand, in: RoundedRectangle(cornerRadius: 18)).opacity(enabled ? 1 : 0.45)
        }.buttonStyle(PressStyle())
    }
}
struct PressStyle: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(Theme.spring, value: configuration.isPressed) } }

struct RoundIcon: View {
    let symbol: String, label: LocalizedStringKey; var size: CGFloat = 40; var action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: { Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).frame(width: size, height: size).background(.ultraThinMaterial, in: Circle()).contentShape(Circle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Swatches plus the system colour picker for anything else.
struct ColourRow: View {
    var palette = ["FFFFFF", "000000", "8B5CF6", "EC4899", "06B6D4", "F59E0B", "EF4444", "10B981", "3B82F6", "F9A8D4", "FDE68A", "A7F3D0", "1E1B4B", "78350F"]
    @Binding var hex: String
    var onPick: () -> Void = {}
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ColorPicker("Custom colour", selection: Binding(get: { Color(hex: hex) }, set: { hex = $0.hexString; onPick() })).labelsHidden()
                ForEach(palette, id: \.self) { c in
                    Button { hex = c; onPick(); Haptics.select() } label: {
                        Circle().fill(Color(hex: c)).frame(width: 30, height: 30).overlay(Circle().strokeBorder(Color.primary.opacity(0.2)))
                            .padding(3).overlay(Circle().strokeBorder(Theme.purple, lineWidth: hex == c ? 2.5 : 0))
                    }.buttonStyle(.plain).accessibilityLabel("Colour \(c)").accessibilityAddTraits(hex == c ? .isSelected : [])
                }
            }.padding(.horizontal, Theme.Space.m).padding(.vertical, 2)
        }
    }
}

struct BusyOverlay: View {
    let title: String; var progress: Double?; var onCancel: (() -> Void)?
    @State private var spin = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.15), lineWidth: 6)
                    Circle().trim(from: 0, to: progress.map { max($0, 0.02) } ?? 0.28).stroke(Theme.aurora, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(progress == nil ? (spin ? 360 : 0) : -90))
                    if let progress { Text(progress, format: .percent.precision(.fractionLength(0))).font(.footnote.bold().monospacedDigit()) } else { Image(systemName: "sparkle").foregroundStyle(Theme.aurora) }
                }.frame(width: 64, height: 64)
                Text(title).font(.headline).multilineTextAlignment(.center)
                if let onCancel { Button("Cancel", role: .cancel, action: onCancel).buttonStyle(.bordered) }
            }
            .padding(28).frame(maxWidth: 280).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
        .onAppear { if !AppInfo.Launch.isTesting { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true } } }
        .accessibilityElement(children: .contain).transition(.opacity)
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey; var action: (() -> Void)?
    var body: some View {
        HStack { Text(title).font(Theme.title(20)); Spacer(); if let action { Button("See all", action: action).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.purple) } }.padding(.horizontal, Theme.Space.m).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    func errorAlert(_ error: Binding<AppError?>) -> some View {
        alert("Something went wrong", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } }), presenting: error.wrappedValue) { e in
            if case .permissionDenied = e { Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } }
            Button("OK", role: .cancel) {}
        } message: { Text($0.localizedDescription) }
    }
    func panelBackground() -> some View { background(.regularMaterial) }
}

extension Error {
    /// nil for cancellations, which aren't failures.
    var asAppError: AppError? {
        if self is CancellationError { return nil }
        if let a = self as? AppError { return a == .cancelled ? nil : a }
        return .exportFailed(localizedDescription)
    }
}
