import SwiftUI
import SwiftData

struct ProjectsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(ProjectService.self) private var service
    @Query private var all: [ProjectRecord]
    @State private var search = ""; @State private var byName = false; @State private var kind: ProjectKind?
    @State private var renaming: ProjectRecord?; @State private var name = ""; @State private var deleting: ProjectRecord?; @State private var error: AppError?
    private var items: [ProjectRecord] {
        all.filter { (kind == nil || $0.kind == kind) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
            .sorted { byName ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.modifiedAt > $1.modifiedAt }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                ScrollView(.horizontal, showsIndicators: false) { HStack { Chip(title: String(localized: "All"), active: kind == nil) { kind = nil }; ForEach(ProjectKind.allCases, id: \.self) { k in Chip(title: k.title, active: kind == k) { kind = k } } }.padding(.horizontal) }.padding(.vertical, 6)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(items) { p in
                        Button { router.open(p) } label: { ProjectCard(project: p, revision: service.revision) }.buttonStyle(PressStyle()).accessibilityIdentifier("project-card")
                            .contextMenu { actions(p) }.overlay(alignment: .topTrailing) { Menu { actions(p) } label: { Image(systemName: "ellipsis").font(.footnote.bold()).foregroundStyle(.white).frame(width: 32, height: 32).background(.black.opacity(0.45), in: Circle()).padding(6) }.accessibilityLabel("Options for \(p.name)") }
                    }
                }.padding(.horizontal)
                AdBanner().padding()
            }
            .overlay { if items.isEmpty { ContentUnavailableView { Label(all.isEmpty ? "No projects yet" : "Nothing found", systemImage: "folder") } description: { Text(all.isEmpty ? "Everything you edit is saved here automatically." : "Try another word or filter.") } actions: { if all.isEmpty { Button("Edit a photo") { router.pickPhoto(for: nil) }.buttonStyle(.borderedProminent) } } } }
            .background(Theme.background).navigationTitle("Projects").searchable(text: $search, prompt: "Search projects")
            .toolbar { Menu { Picker("Sort by", selection: $byName) { Label("Date", systemImage: "calendar").tag(false); Label("Name", systemImage: "textformat").tag(true) } } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Sort") }
            .alert("Rename project", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) { TextField("Name", text: $name); Button("Save") { if let r = renaming { service.rename(r, to: name) } }; Button("Cancel", role: .cancel) {} }
            .confirmationDialog("Delete this project?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in Button("Delete", role: .destructive) { service.delete(p) } } message: { _ in Text("The project and its media copies are removed from this device. Photos in your library stay.") }
            .errorAlert($error)
        }
    }
    @ViewBuilder private func actions(_ p: ProjectRecord) -> some View {
        Button("Continue editing", systemImage: "pencil") { router.open(p) }
        Button("Rename", systemImage: "character.cursor.ibeam") { name = p.name; renaming = p }
        Button("Duplicate", systemImage: "plus.square.on.square") { do { try service.duplicate(p) } catch { self.error = error.asAppError } }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = p }
    }
}
