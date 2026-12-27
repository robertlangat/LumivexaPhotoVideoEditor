import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var notice: LocalizedStringKey?
    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                Section("Camera") {
                    Toggle("Highest photo quality", isOn: $s.cameraHighQuality); Toggle("Mirror selfies", isOn: $s.mirrorSelfie); Toggle("Also save the original", isOn: $s.saveOriginal); Toggle("Grid", isOn: $s.cameraGrid)
                    Picker("Countdown timer", selection: $s.cameraTimer) { Text("Off").tag(0); Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10) }
                }
                Section("Export defaults") {
                    Picker("Photo quality", selection: $s.photoQuality) { Text("Smaller file").tag(0.75); Text("Balanced").tag(0.85); Text("High").tag(0.92); Text("Maximum").tag(1.0) }
                    Picker("Video resolution", selection: $s.videoResolution) { ForEach(VideoResolution.allCases) { Text($0.title).tag($0) } }
                    Picker("Frame rate", selection: $s.frameRate) { ForEach([24, 30, 60], id: \.self) { Text("\($0) FPS").tag($0) } }
                }
                Section("App") {
                    Picker("Appearance", selection: $s.appearance) { ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) } }.accessibilityIdentifier("appearance")
                    Toggle("Haptic feedback", isOn: $s.haptics)
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: { LabeledContent("Language", value: Locale.current.localizedString(forLanguageCode: Bundle.main.preferredLocalizations.first ?? "en") ?? "English") }
                    NavigationLink("Storage") { StorageView() }
                    Button("Show the introduction again") { settings.hasOnboarded = false }
                }
                Section("Privacy") {
                    NavigationLink("How your data is handled") { PrivacyView() }
                    Button("App permissions") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                    if AdService.shared.config.enabled { Button("Advertisement privacy") { if AdService.shared.privacyOptionsRequired { Task { await AdService.shared.showPrivacyOptions() } } else { notice = "No extra ad choices apply in your region. You can change tracking for Lumivexa in the Settings app." } } }
                    if MetaEvents.shared.config.isConfigured { Toggle(isOn: Binding(get: { MetaEvents.shared.isSharing }, set: { MetaEvents.shared.setSharing($0) })) { VStack(alignment: .leading, spacing: 3) { Text("Share app activity with Meta"); Text("Tells us if our Facebook and Instagram ads work. Never includes your photos, videos or projects.").font(.caption).foregroundStyle(.secondary) } } }
                }
                Section("Help") {
                    NavigationLink("Frequently asked questions") { DocumentView(title: "FAQ", file: "faq") }
                    Button("Contact support") { if let u = URL(string: "mailto:\(AppInfo.supportEmail)?subject=Lumivexa%20\(AppInfo.version)") { openURL(u) { if !$0 { notice = "Write to us at \(AppInfo.supportEmail)" } } } }
                    if AdService.shared.config.enabled { Button("Report an advertisement") { if let u = URL(string: "mailto:\(AppInfo.supportEmail)?subject=Lumivexa%20ad%20report") { openURL(u) { if !$0 { notice = "Write to us at \(AppInfo.supportEmail) and describe the ad." } } } } }
                    Button("Rate Lumivexa") { if let u = AppInfo.storeURL { openURL(u.appending(queryItems: [.init(name: "action", value: "write-review")])) } else { notice = "Ratings open once Lumivexa is on the App Store. Thank you for wanting to help!" } }
                    ShareLink("Share Lumivexa", item: AppInfo.storeURL?.absoluteString ?? String(localized: "I'm editing with Lumivexa, a completely free photo and video editor. Capture. Enhance. Shine."))
                }
                Section("About") {
                    NavigationLink("Privacy Policy") { DocumentView(title: "Privacy Policy", file: "privacy") }
                    NavigationLink("Terms of Use") { DocumentView(title: "Terms of Use", file: "terms") }
                    NavigationLink("Acknowledgements") { DocumentView(title: "Acknowledgements", file: "acknowledgements") }
                    NavigationLink("About Lumivexa") { AboutView() }
                    LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))").accessibilityIdentifier("version")
                }
            }
            .scrollContentBackground(.hidden).background(Theme.background).navigationTitle("Settings").tint(Theme.purple)
            .alert("Lumivexa", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }), presenting: notice) { _ in Button("OK") {} } message: { Text($0) }
        }
    }
}

struct StorageView: View {
    @Environment(ProjectService.self) private var service
    @State private var projects: Int64 = 0; @State private var temp: Int64 = 0; @State private var confirm = false
    var body: some View {
        Form {
            Section { LabeledContent("Projects", value: projects.fileSize); LabeledContent("Temporary files", value: temp.fileSize); LabeledContent("Free on device", value: Files.freeSpace.fileSize) }
            Section { Button("Clear cache") { Files.clearTemporary(); ThumbnailCache.shared.removeAll(); URLCache.shared.removeAllCachedResponses(); refresh(); Haptics.success() } } footer: { Text("Removes previews and leftover export files. Projects and saved photos stay.") }
            Section { Button("Delete all projects", role: .destructive) { confirm = true } } footer: { Text("Photos and videos in your library are not affected.") }
        }.scrollContentBackground(.hidden).background(Theme.background).navigationTitle("Storage").onAppear(perform: refresh)
        .confirmationDialog("Delete every project?", isPresented: $confirm, titleVisibility: .visible) { Button("Delete all", role: .destructive) { service.deleteAll(); refresh() } } message: { Text("This can't be undone.") }
    }
    private func refresh() { projects = service.usedBytes; temp = Files.size(Files.temporary) }
}
struct PrivacyView: View {
    var body: some View { List {
        ForEach([("iphone", "Editing happens on this device", "Photos and videos are processed here. Lumivexa has no server and never uploads your media."), ("face.dashed", "Faces are measured, not recognised", "Beauty and makeup use the position of eyes, lips and skin for the moment you edit. Those measurements are never saved or shared, and never identify anyone."), ("person.crop.circle.badge.xmark", "No account", "There is nothing to sign up for."), ("photo.on.rectangle", "You choose what we see", "The photo picker hands over only the pictures you select."), ("megaphone", "Ads stay separate", "Google AdMob may use device data to show ads. It never receives your photos, videos or projects."), ("chart.bar", "Measuring our own ads", "If you allow it, Meta is told that the app was opened and that something was exported. Never what it was. You can switch this off in Settings.")], id: \.0) { i in Label { VStack(alignment: .leading, spacing: 4) { Text(LocalizedStringKey(i.1)).font(.headline); Text(LocalizedStringKey(i.2)).font(.subheadline).foregroundStyle(.secondary) } } icon: { Image(systemName: i.0).foregroundStyle(Theme.brand) }.padding(.vertical, 6) }
    }.scrollContentBackground(.hidden).background(Theme.background).navigationTitle("Your privacy") }
}
struct AboutView: View {
    var body: some View { ScrollView { VStack(spacing: 18) { Image("BrandMark").resizable().scaledToFit().frame(width: 110).padding(20).background(Theme.ink, in: RoundedRectangle(cornerRadius: 34)); Text("Lumivexa").font(Theme.title(32)); Text(AppInfo.slogan).foregroundStyle(Theme.brand).font(.headline); Text("A camera, photo editor, video editor and collage maker where every tool is free. No subscriptions, no purchases, no watermarks and no limits.").multilineTextAlignment(.center).foregroundStyle(.secondary); Text("\(FilterLibrary.shared.all.count) filters · \(StickerLibrary.shared.all.count) stickers · \(TemplateLibrary.shared.all.count) templates · \(CollageLibrary.all.count) layouts").font(.footnote).multilineTextAlignment(.center) }.padding(30) }.frame(maxWidth: .infinity).background(Theme.background).navigationTitle("About").navigationBarTitleDisplayMode(.inline) }
}

/// Minimal reader for the bundled Markdown documents: headings, bullets and paragraphs.
struct DocumentView: View {
    let title: LocalizedStringKey; let file: String
    private var lines: [String] { Bundle.main.url(forResource: file, withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.components(separatedBy: "\n") ?? [] }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 10) { ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
            if l.hasPrefix("# ") { Text(l.dropFirst(2)).font(Theme.title(26)) } else if l.hasPrefix("## ") { Text(l.dropFirst(3)).font(.headline).padding(.top, 10).accessibilityAddTraits(.isHeader) }
            else if l.hasPrefix("- ") { HStack(alignment: .top) { Text("•"); Text(LocalizedStringKey(String(l.dropFirst(2)))) } } else if !l.isEmpty { Text(LocalizedStringKey(l)) }
        } }.padding().frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity) }.background(Theme.background).navigationTitle(title).navigationBarTitleDisplayMode(.inline).textSelection(.enabled)
    }
}
