import SwiftUI
import PhotosUI

struct PhotoToolPanel: View {
    @Bindable var model: PhotoEditorModel
    let tool: PhotoTool
    @Binding var brush: BrushSettings
    @State private var adjust = AdjustmentKind.exposure
    @State private var beauty = BeautyTool.smooth
    @State private var makeup = MakeupTool.lipstick
    @State private var effect: CreativeEffect?
    @State private var curve = 0
    @State private var band = 0
    @State private var colourTab = 0
    @State private var cropTab = 0
    @State private var stickers = false
    @State private var pick: PhotosPickerItem?
    @State private var resizeText = ""

    var body: some View {
        Group {
            switch tool {
            case .ai: ai
            case .adjust: adjustments
            case .filters: FilterPicker(filterID: $model.state.filterID, intensity: $model.state.filterIntensity, source: model.proxy, sourceKey: model.project.id.uuidString + (model.state.baseFile ?? ""), onEnd: model.commit)
            case .effects: effects
            case .beauty: beautyPanel
            case .makeup: makeupPanel
            case .crop: crop
            case .background: background
            case .retouch: retouch
            case .brush: brushPanel
            case .text: textStart
            case .stickers: StickerPicker { id in model.add(.sticker(id, canvas: model.outputSize)) }.frame(height: 270)
            case .curves: curves
            case .colour: colour
            case .frame: frame
            case .overlay: overlay
            }
        }
        .padding(.bottom, 8)
    }

    private func strip<C: View>(@ViewBuilder _ c: () -> C) -> some View { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { c() }.padding(.horizontal, 10) } }

    // MARK: Enhance
    private var ai: some View {
        VStack(spacing: 14) {
            strip {
                ToolButton(title: String(localized: "Auto"), symbol: "wand.and.rays") { model.autoEnhance() }
                ToolButton(title: String(localized: "Auto Colour"), symbol: "eyedropper.halffull") { model.autoColour() }
                ToolButton(title: String(localized: "Restore"), symbol: "sparkles.rectangle.stack") { model.superResolve(scale: 1) }
                ToolButton(title: String(localized: "Upscale 2×"), symbol: "arrow.up.backward.and.arrow.down.forward") { model.superResolve(scale: 2) }
                ToolButton(title: String(localized: "Upscale 4×"), symbol: "arrow.up.left.and.arrow.down.right") { model.superResolve(scale: 4) }
                ToolButton(title: String(localized: "Smart Crop"), symbol: "crop") { model.smartCrop(aspect: nil) }
                ToolButton(title: String(localized: "Cut Out"), symbol: "person.crop.rectangle") { model.setBackground(.transparent); model.tool = .background }
                ToolButton(title: String(localized: "Remove"), symbol: "eraser") { brush.retouch = .remove; model.tool = .retouch }
            }
            Group {
                EditSlider(title: String(localized: "Low Light"), value: $model.state.lowLight, onEnd: model.commit)
                EditSlider(title: String(localized: "Noise Reduction"), value: value(.noiseReduction), onEnd: model.commit)
            }.padding(.horizontal)
            Text("Everything runs on your device. Restore and Upscale use a bundled neural network.").font(.caption).foregroundStyle(.secondary).padding(.horizontal)
        }.padding(.top, 6)
    }

    private func value(_ k: AdjustmentKind) -> Binding<Double> { Binding(get: { model.state[k] }, set: { model.state[k] = $0 }) }
    private var adjustments: some View {
        VStack(spacing: 12) {
            EditSlider(title: adjust.title, value: value(adjust), range: adjust.range, onEnd: model.commit).padding(.horizontal)
            strip { ForEach(AdjustmentKind.allCases) { k in ToolButton(title: k.title, symbol: k.symbol, active: adjust == k, marked: model.state[k] != 0) { adjust = k } } }
        }.padding(.top, 6)
    }

    private var effects: some View {
        VStack(spacing: 10) {
            if let e = effect ?? CreativeEffect.allCases.first(where: { model.state.effects[$0.rawValue] != nil }), model.state.effects[e.rawValue] != nil {
                EditSlider(title: e.title, value: Binding(get: { (model.state.effects[e.rawValue]?.intensity ?? 0) * 100 }, set: { model.state.effects[e.rawValue] = $0 > 0.5 ? EffectLayer(intensity: $0 / 100) : nil }), defaultValue: 70, onEnd: model.commit).padding(.horizontal)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(CreativeEffect.allCases) { e in
                        let on = model.state.effects[e.rawValue] != nil, src = model.proxy
                        Button { Haptics.select(); effect = e; model.edit { $0.effects[e.rawValue] = on ? nil : EffectLayer() } } label: {
                            VStack(spacing: 5) {
                                AsyncThumb(key: "e-\(e.rawValue)-\(src == nil ? "none" : model.project.id.uuidString)") { (src ?? Samples.image("sunset")).flatMap { RenderContext.uiImage(EffectsEngine.apply(e, intensity: 0.85, to: $0.fitted(longSide: 260))) } }
                                    .frame(width: 72, height: 78).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.brand, lineWidth: on ? 3 : 0))
                                Text(e.title).font(.caption2).lineLimit(1).frame(width: 74)
                            }
                        }.buttonStyle(.plain).accessibilityLabel(e.title).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("effect-\(e.rawValue)")
                    }
                }.padding(.horizontal)
            }.frame(height: 104)
            Text("Tap to combine effects.").font(.caption).foregroundStyle(.secondary)
        }.padding(.top, 6)
    }

    @ViewBuilder private var faceNotice: some View {
        if model.facesReady && model.inputs.faces.isEmpty { Label("No face found. These tools need a clearly visible face.", systemImage: "face.dashed").font(.footnote).foregroundStyle(.secondary).padding(.horizontal) }
    }
    private var beautyPanel: some View {
        VStack(spacing: 10) {
            faceNotice
            EditSlider(title: beauty.title, value: Binding(get: { model.state[beauty] }, set: { model.state[beauty] = $0 }), onEnd: model.commit).padding(.horizontal)
            strip {
                Chip(title: String(localized: "Auto")) { model.autoBeauty() }
                ForEach(BeautyPreset.all) { p in let v = Dictionary(uniqueKeysWithValues: p.values.map { ($0.key.rawValue, $0.value) }); Chip(title: p.title, active: model.state.beauty == v) { model.edit { $0.beauty = v } } }
                Chip(title: String(localized: "Reset")) { model.edit { $0.beauty = [:] } }
            }
            strip { ForEach(BeautyTool.allCases) { t in ToolButton(title: t.title, symbol: t.symbol, active: beauty == t, marked: model.state[t] != 0) { beauty = t } } }
        }.padding(.top, 6)
    }
    private var makeupPanel: some View {
        VStack(spacing: 10) {
            faceNotice
            let layer = Binding(get: { model.state[makeup] }, set: { model.state[makeup] = $0 })
            HStack(spacing: 18) {
                EditSlider(title: String(localized: "Intensity"), value: layer.intensity.scaled(by: 100), onEnd: model.commit)
                EditSlider(title: String(localized: "Opacity"), value: layer.opacity.scaled(by: 100), defaultValue: 70, onEnd: model.commit)
            }.padding(.horizontal)
            ColourRow(palette: makeup.palette, hex: Binding(get: { model.state[makeup].colour }, set: { c in var l = model.state[makeup]; l.colour = c; if l.intensity == 0 { l.intensity = 0.6 }; model.state[makeup] = l }), onPick: model.commit)
            strip {
                ForEach(MakeupPreset.all) { p in let v = Dictionary(uniqueKeysWithValues: p.layers.map { ($0.key.rawValue, $0.value) }); Chip(title: p.title, active: model.state.makeup == v) { model.edit { $0.makeup = v } } }
                Chip(title: String(localized: "Reset")) { model.edit { $0.makeup = [:] } }
            }
            strip { ForEach(MakeupTool.allCases) { t in ToolButton(title: t.title, symbol: t.symbol, active: makeup == t, marked: model.state.makeup[t.rawValue] != nil) { makeup = t } } }
        }.padding(.top, 6)
    }

    // MARK: Crop
    static let aspects: [(String, Double?)] = [("Free", nil), ("1:1", 1), ("4:5", 0.8), ("3:4", 0.75), ("4:3", 4 / 3), ("2:3", 2 / 3), ("3:2", 1.5), ("9:16", 9 / 16), ("16:9", 16 / 9), ("21:9", 21 / 9)]
    private var crop: some View {
        VStack(spacing: 12) {
            Picker("Crop options", selection: $cropTab) { Text("Shape").tag(0); Text("Straighten").tag(1); Text("Perspective").tag(2); Text("Size").tag(3) }.pickerStyle(.segmented).padding(.horizontal)
            switch cropTab {
            case 0:
                strip { ForEach(Self.aspects, id: \.0) { a in Chip(title: a.0, active: brush.cropAspect == a.1) { brush.cropAspect = a.1; setAspect(a.1) } } }
                strip {
                    ToolButton(title: String(localized: "Rotate"), symbol: "rotate.right") { model.edit { $0.geometry.quarterTurns = ($0.geometry.quarterTurns + 1) % 4; $0.geometry.crop = .full } }
                    ToolButton(title: String(localized: "Flip H"), symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", active: model.state.geometry.flipH) { model.edit { $0.geometry.flipH.toggle() } }
                    ToolButton(title: String(localized: "Flip V"), symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down", active: model.state.geometry.flipV) { model.edit { $0.geometry.flipV.toggle() } }
                    ToolButton(title: String(localized: "Smart"), symbol: "wand.and.stars") { model.smartCrop(aspect: brush.cropAspect) }
                    ToolButton(title: String(localized: "Reset"), symbol: "arrow.counterclockwise") { brush.cropAspect = nil; model.edit { $0.geometry = .init() } }
                }
            case 1: EditSlider(title: String(localized: "Straighten"), value: $model.state.geometry.straighten, range: -45...45, format: { String(format: "%.1f°", $0) }, onEnd: model.commit).padding(.horizontal).padding(.vertical, 16)
            case 2:
                VStack { EditSlider(title: String(localized: "Horizontal"), value: $model.state.geometry.perspectiveH.scaled(by: 100), range: -100...100, onEnd: model.commit); EditSlider(title: String(localized: "Vertical"), value: $model.state.geometry.perspectiveV.scaled(by: 100), range: -100...100, onEnd: model.commit) }.padding(.horizontal)
            default:
                VStack(alignment: .leading, spacing: 10) {
                    Text("Longest side of the finished photo").font(.footnote).foregroundStyle(.secondary)
                    strip { Chip(title: String(localized: "Full size"), active: model.state.resizeLongSide == nil) { model.edit { $0.resizeLongSide = nil }; resizeText = "" }; ForEach([4096, 2048, 1080, 720], id: \.self) { n in Chip(title: "\(n) px", active: model.state.resizeLongSide == n) { model.edit { $0.resizeLongSide = n } } } }
                    HStack { TextField("Custom, in pixels", text: $resizeText).keyboardType(.numberPad).textFieldStyle(.roundedBorder); Button("Apply") { if let n = Int(resizeText), n >= 16, n <= 16000 { model.edit { $0.resizeLongSide = n } } }.disabled((Int(resizeText) ?? 0) < 16) }
                }.padding(.horizontal)
            }
        }.padding(.top, 6)
    }
    private func setAspect(_ a: Double?) {
        guard let a else { return }
        let s = model.sourceSize, turned = model.state.geometry.quarterTurns % 2 != 0, now = turned ? s.height / s.width : s.width / s.height
        let c = model.state.geometry.crop.cg
        model.edit { $0.geometry.crop = SmartCrop.rect(around: CGRect(x: c.midX - 0.5, y: c.midY - 0.5, width: 1, height: 1), imageAspect: now, aspect: a) }
    }

    // MARK: Background
    private var background: some View {
        VStack(spacing: 12) {
            strip {
                ToolButton(title: String(localized: "Original"), symbol: "photo", active: model.state.background.mode == .original) { model.setBackground(.original) }
                ToolButton(title: String(localized: "Remove"), symbol: "checkerboard.rectangle", active: model.state.background.mode == .transparent) { model.setBackground(.transparent) }
                ToolButton(title: String(localized: "White"), symbol: "square", active: model.state.background.mode == .colour && model.state.background.colours.first == "FFFFFF") { model.setBackground(.colour) { $0.colours = ["FFFFFF", $0.colours.last ?? "EC4899"] } }
                ToolButton(title: String(localized: "Blur"), symbol: "camera.aperture", active: model.state.background.mode == .blur) { model.setBackground(.blur) }
                ToolButton(title: String(localized: "Colour"), symbol: "paintpalette", active: model.state.background.mode == .colour && model.state.background.colours.first != "FFFFFF") { model.setBackground(.colour) { $0.colours[0] = "8B5CF6" } }
                ToolButton(title: String(localized: "Gradient"), symbol: "circle.lefthalf.filled", active: model.state.background.mode == .gradient) { model.setBackground(.gradient) { $0.colours = ["8B5CF6", "EC4899"] } }
                PhotosPicker(selection: $pick, matching: .images) { pickerLabel(String(localized: "Photo"), "photo.badge.plus", model.state.background.mode == .image) }.onChange(of: pick) { load { data in model.importPicture(data) { s, n in s.background.imageFile = n }; model.setBackground(.image) } }
                ForEach(Samples.names.filter { $0 != "cat" && $0 != "portrait" && $0 != "coffee" }, id: \.self) { n in
                    Button { model.setBackground(.image) { $0.imageFile = "sample:" + n } } label: { VStack(spacing: 6) { AsyncThumb(key: "bg-\(n)") { Samples.image(n).flatMap { RenderContext.uiImage($0.fitted(longSide: 160)) } }.frame(width: 46, height: 40).clipShape(RoundedRectangle(cornerRadius: 12)); Text(n.capitalized).font(.caption2) }.frame(width: 60) }.buttonStyle(.plain)
                }
            }
            if model.state.background.mode == .colour || model.state.background.mode == .gradient { ColourRow(hex: $model.state.background.colours[0], onPick: model.commit) }
            if model.state.background.mode == .gradient { ColourRow(hex: $model.state.background.colours[1], onPick: model.commit) }
            if model.state.background.mode == .blur { EditSlider(title: String(localized: "Blur"), value: $model.state.background.blur, defaultValue: 50, onEnd: model.commit).padding(.horizontal) }
            if model.state.background.mode != .original { EditSlider(title: String(localized: "Edge softness"), value: $model.state.background.feather, defaultValue: 20, onEnd: model.commit).padding(.horizontal) }
            HStack {
                Chip(title: String(localized: "Erase"), active: brush.cutActive && !brush.cutRestores) { brush.cutActive.toggle(); brush.cutRestores = false }
                Chip(title: String(localized: "Restore"), active: brush.cutActive && brush.cutRestores) { if brush.cutRestores && brush.cutActive { brush.cutActive = false } else { brush.cutActive = true; brush.cutRestores = true } }
                if brush.cutActive { EditSlider(title: String(localized: "Brush"), value: $brush.size, range: 5...100, defaultValue: 35) }
            }.padding(.horizontal)
        }.padding(.top, 6)
    }

    private func pickerLabel(_ t: String, _ s: String, _ on: Bool = false) -> some View {
        VStack(spacing: 6) { Image(systemName: s).font(.system(size: 19, weight: .medium)).frame(width: 46, height: 40).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).background(on ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.07)), in: RoundedRectangle(cornerRadius: Theme.Radius.control)); Text(t).font(.caption2) }.frame(width: 66).foregroundStyle(.primary)
    }
    private func load(_ use: @escaping (Data) -> Void) {
        guard let item = pick else { return }; pick = nil
        Task { if let d = try? await item.loadTransferable(type: Data.self) { use(d) } else { model.error = .unreadableMedia } }
    }

    // MARK: Brushes
    private var retouch: some View {
        VStack(spacing: 12) {
            strip {
                ToolButton(title: String(localized: "Remove"), symbol: "eraser", active: brush.retouch == .remove) { brush.retouch = .remove }
                ToolButton(title: String(localized: "Heal"), symbol: "bandage", active: brush.retouch == .heal) { brush.retouch = .heal; brush.size = min(brush.size, 25) }
                ToolButton(title: String(localized: "Clone"), symbol: "square.on.square.dashed", active: brush.retouch == .clone) { brush.retouch = .clone; brush.cloneSource = nil }
                if brush.retouch == .clone { ToolButton(title: String(localized: "New Source"), symbol: "scope") { brush.cloneSource = nil } }
                ToolButton(title: String(localized: "Clear"), symbol: "arrow.counterclockwise") { model.edit { $0.retouch = [] } }
            }
            EditSlider(title: String(localized: "Brush size"), value: $brush.size, range: 3...100, defaultValue: 35).padding(.horizontal)
            Text(brush.retouch == .remove ? "Paint over what you want gone, then lift your finger." : brush.retouch == .heal ? "Tap or paint over small marks." : brush.cloneSource == nil ? "Tap the area to copy from." : "Now paint where the copy should go.").font(.caption).foregroundStyle(.secondary)
        }.padding(.top, 6)
    }
    private static let brushes: [(BrushKind, String, String)] = [(.light, "Lighten", "sun.max"), (.dark, "Darken", "moon"), (.warm, "Warm", "flame"), (.cool, "Cool", "snowflake"), (.vivid, "Vivid", "drop.fill"), (.splash, "Colour Splash", "paintbrush"), (.blur, "Blur", "drop.circle"), (.mosaic, "Mosaic", "hexagon"), (.pixelate, "Pixelate", "squareshape.split.3x3"), (.draw, "Draw", "pencil.tip"), (.neon, "Neon", "lightbulb")]
    private var brushPanel: some View {
        VStack(spacing: 12) {
            strip {
                ForEach(Self.brushes, id: \.0) { b in ToolButton(title: String(localized: String.LocalizationValue(b.1)), symbol: b.2, active: brush.kind == b.0) { brush.kind = b.0 } }
                ToolButton(title: String(localized: "Clear"), symbol: "arrow.counterclockwise") { model.edit { $0.strokes.removeAll { $0.kind != .erase && $0.kind != .restore } } }
            }
            if brush.kind == .draw || brush.kind == .neon { ColourRow(hex: $brush.colour) }
            HStack(spacing: 18) { EditSlider(title: String(localized: "Brush size"), value: $brush.size, range: 3...100, defaultValue: 35); if [.light, .dark, .warm, .cool, .vivid, .blur].contains(brush.kind) { EditSlider(title: String(localized: "Strength"), value: $brush.strength, range: 5...100, defaultValue: 60) } }.padding(.horizontal)
            Text(brush.kind == .splash ? "Paint to bring colour back; the rest turns grey." : "Paint on the photo. Pinch to zoom in.").font(.caption).foregroundStyle(.secondary)
        }.padding(.top, 6)
    }

    private var textStart: some View {
        VStack(spacing: 12) {
            GradientButton(title: "Add text", symbol: "plus") { var e = CanvasElement.text(String(localized: "Your text")); e.h = TextRenderer.unitHeight(e, canvas: model.outputSize); model.add(e) }.padding(.horizontal).accessibilityIdentifier("add-text")
            strip { ForEach(["Marker Felt", "Didot", "Snell Roundhand", "Futura", "American Typewriter", "SF Serif", "Chalkduster", "Bodoni 72"], id: \.self) { f in
                Button { var e = CanvasElement.text(String(localized: "Lumivexa"), font: f); e.h = TextRenderer.unitHeight(e, canvas: model.outputSize); model.add(e) } label: { Text("Lumivexa").font(Font(FontLibrary.font(f, size: 20, bold: true))).padding(.horizontal, 16).frame(height: 52).background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14)) }.buttonStyle(.plain).accessibilityLabel("Add text in \(f)")
            } }
        }.padding(.vertical, 10)
    }

    // MARK: Colour
    private var curves: some View {
        let paths: [WritableKeyPath<CurveSet, [Double]>] = [\.master, \.red, \.green, \.blue], colours: [Color] = [.primary, .red, .green, .blue]
        return HStack(spacing: 16) {
            VStack(spacing: 8) { ForEach(0..<4, id: \.self) { i in Button { curve = i } label: { Circle().fill(colours[i]).frame(width: 26, height: 26).padding(4).overlay(Circle().strokeBorder(Theme.purple, lineWidth: curve == i ? 2.5 : 0)) }.buttonStyle(.plain).accessibilityLabel(["All channels", "Red", "Green", "Blue"][i]) }
                Button { model.edit { $0.curves[keyPath: paths[curve]] = CurveSet.line } } label: { Image(systemName: "arrow.counterclockwise") }.accessibilityLabel("Reset curve") }
            CurveEditor(points: Binding(get: { model.state.curves[keyPath: paths[curve]] }, set: { model.state.curves[keyPath: paths[curve]] = $0 }), colour: colours[curve], onEnd: model.commit).frame(height: 190)
        }.padding()
    }
    private static let bands: [(String, String)] = [("Red", "EF4444"), ("Orange", "F97316"), ("Yellow", "EAB308"), ("Green", "22C55E"), ("Aqua", "06B6D4"), ("Blue", "3B82F6"), ("Purple", "8B5CF6"), ("Magenta", "EC4899")]
    private var colour: some View {
        VStack(spacing: 10) {
            Picker("Colour mode", selection: $colourTab) { Text("HSL").tag(0); Text("Balance").tag(1) }.pickerStyle(.segmented).padding(.horizontal)
            if colourTab == 0 {
                HStack(spacing: 10) { ForEach(0..<8, id: \.self) { i in Button { band = i; Haptics.select() } label: { Circle().fill(Color(hex: Self.bands[i].1)).frame(width: 28, height: 28).padding(3).overlay(Circle().strokeBorder(.primary, lineWidth: band == i ? 2 : 0)) }.buttonStyle(.plain).accessibilityLabel(Self.bands[i].0) } }
                Group {
                    EditSlider(title: String(localized: "Hue"), value: $model.state.hsl[band].hue.scaled(by: 100), range: -100...100, onEnd: model.commit)
                    EditSlider(title: String(localized: "Saturation"), value: $model.state.hsl[band].saturation.scaled(by: 100), range: -100...100, onEnd: model.commit)
                    EditSlider(title: String(localized: "Luminance"), value: $model.state.hsl[band].luminance.scaled(by: 100), range: -100...100, onEnd: model.commit)
                }.padding(.horizontal)
            } else {
                let zones: [WritableKeyPath<ColourBalance, [Double]>] = [\.shadows, \.midtones, \.highlights]; let z = zones[min(band, 2)]
                HStack { ForEach(0..<3, id: \.self) { i in Chip(title: [String(localized: "Shadows"), String(localized: "Midtones"), String(localized: "Highlights")][i], active: min(band, 2) == i) { band = i } } }
                ForEach(0..<3, id: \.self) { c in EditSlider(title: [String(localized: "Cyan – Red"), String(localized: "Magenta – Green"), String(localized: "Yellow – Blue")][c], value: Binding(get: { model.state.balance[keyPath: z][c] * 100 }, set: { model.state.balance[keyPath: z][c] = $0 / 100 }), range: -100...100, onEnd: model.commit).padding(.horizontal) }
            }
        }.padding(.top, 6)
    }

    // MARK: Frame & overlay
    private var frame: some View {
        VStack(spacing: 10) {
            strip { ForEach(FrameStyle.allCases) { s in Chip(title: s.title, active: model.state.frame.style == s) { model.edit { $0.frame.style = s; if s == .shadow && $0.frame.colour == "FFFFFF" { $0.frame.colour = "F3F1FA" } } } } }
            if model.state.frame.style != .none { EditSlider(title: String(localized: "Width"), value: $model.state.frame.width, range: 2...100, defaultValue: 40, onEnd: model.commit).padding(.horizontal); ColourRow(hex: $model.state.frame.colour, onPick: model.commit) }
            if model.state.frame.style == .gradient || model.state.frame.style == .double { ColourRow(hex: $model.state.frame.secondColour, onPick: model.commit) }
            HStack { Text("Canvas").font(.subheadline.weight(.medium)); Spacer(); if model.state.frame.canvasAspect != nil { Toggle("Blur fill", isOn: Binding(get: { model.state.frame.canvasBlur }, set: { v in model.edit { $0.frame.canvasBlur = v } })).font(.footnote).fixedSize() } }.padding(.horizontal)
            strip { ForEach([("None", nil as Double?)] + Self.aspects.dropFirst(), id: \.0) { a in Chip(title: a.0, active: model.state.frame.canvasAspect == a.1) { model.edit { $0.frame.canvasAspect = a.1 } } } }
            if model.state.frame.canvasAspect != nil, !model.state.frame.canvasBlur { ColourRow(hex: $model.state.frame.canvasColour, onPick: model.commit) }
        }.padding(.top, 6)
    }
    private static let gradients = [["8B5CF6", "EC4899"], ["06B6D4", "8B5CF6"], ["F59E0B", "EF4444"], ["10B981", "3B82F6"], ["FDE68A", "F472B6"], ["1E1B4B", "06B6D4"], ["FF7E5F", "FEB47B"], ["C4B5FD", "FBCFE8"]]
    private var overlay: some View {
        VStack(spacing: 10) {
            strip {
                Chip(title: String(localized: "No gradient"), active: model.state.overlay.gradientColours.isEmpty) { model.edit { $0.overlay.gradientColours = [] } }
                ForEach(Self.gradients, id: \.self) { g in Button { Haptics.select(); model.edit { $0.overlay.gradientColours = g } } label: { RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: g.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 46, height: 46).padding(3).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.purple, lineWidth: model.state.overlay.gradientColours == g ? 2.5 : 0)) }.buttonStyle(.plain).accessibilityLabel("Gradient overlay") }
            }
            if !model.state.overlay.gradientColours.isEmpty { HStack(spacing: 18) { EditSlider(title: String(localized: "Strength"), value: $model.state.overlay.gradientOpacity.scaled(by: 100), defaultValue: 40, onEnd: model.commit); EditSlider(title: String(localized: "Angle"), value: $model.state.overlay.gradientAngle, range: 0...360, defaultValue: 90, onEnd: model.commit) }.padding(.horizontal) }
            HStack {
                PhotosPicker(selection: $pick, matching: .images) { Label("Double exposure", systemImage: "photo.stack").font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40).background(Color.primary.opacity(0.08), in: Capsule()) }
                    .onChange(of: pick) { load { d in model.importPicture(d) { s, n in s.overlay.doubleExposureFile = n } } }
                if model.state.overlay.doubleExposureFile != nil { Button("Remove") { model.edit { $0.overlay.doubleExposureFile = nil } } }
            }
            if model.state.overlay.doubleExposureFile != nil { EditSlider(title: String(localized: "Blend"), value: $model.state.overlay.doubleExposureOpacity.scaled(by: 100), defaultValue: 50, onEnd: model.commit).padding(.horizontal) }
        }.padding(.top, 6)
    }
}

struct CurveEditor: View {
    @Binding var points: [Double]; let colour: Color; var onEnd: () -> Void
    @State private var active: Int?
    var body: some View {
        GeometryReader { g in
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06))
                grid(g.size).stroke(Color.primary.opacity(0.12), lineWidth: 0.6)
                line(g.size).stroke(colour, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                ForEach(0..<5, id: \.self) { i in knob(i, g.size) }
            }.contentShape(Rectangle()).gesture(drag(g.size))
        }
    }
    private func grid(_ s: CGSize) -> Path { Path { p in for i in 1..<4 { let t = CGFloat(i) / 4; p.move(to: CGPoint(x: t * s.width, y: 0)); p.addLine(to: CGPoint(x: t * s.width, y: s.height)); p.move(to: CGPoint(x: 0, y: t * s.height)); p.addLine(to: CGPoint(x: s.width, y: t * s.height)) } } }
    private func line(_ s: CGSize) -> Path { Path { p in p.addLines((0...60).map { i in let x = Double(i) / 60; return CGPoint(x: CGFloat(x) * s.width, y: CGFloat(1 - ColourMath.curve(points, x)) * s.height) }) } }
    private func knob(_ i: Int, _ s: CGSize) -> some View {
        Circle().fill(.white).frame(width: 16, height: 16).overlay(Circle().strokeBorder(Theme.purple, lineWidth: active == i ? 4 : 2))
            .position(x: CGFloat(i) / 4 * s.width, y: CGFloat(1 - points[i]) * s.height)
            .accessibilityElement().accessibilityLabel("Curve point \(i + 1)").accessibilityValue("\(Int(points[i] * 100))")
            .accessibilityAdjustableAction { d in points[i] = min(max(points[i] + (d == .increment ? 0.05 : -0.05), 0), 1); onEnd() }
    }
    private func drag(_ s: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { d in
            let near = min(max(Int((d.startLocation.x / s.width * 4).rounded()), 0), 4), i = active ?? near
            active = i; points[i] = min(max(1 - Double(d.location.y / s.height), 0), 1)
        }.onEnded { _ in active = nil; onEnd() }
    }
}
