import SwiftUI

struct FavoritesView: View {
    let model: GalleryModel
    let galleryWidth: Int
    @Environment(\.dismiss) private var dismiss
    @State private var viewer: Artwork?
    @State private var showingFolderEditor = false
    @State private var artworkForFolder: Artwork?
    @State private var showingNoFolders = false

    var body: some View {
        NavigationStack {
            Group {
                if model.favorites.isEmpty && model.favoriteFolders.isEmpty {
                    ContentUnavailableView("Здесь будут сохранённые картины", systemImage: "bookmark",
                                           description: Text("Добавьте произведение в избранное из галереи."))
                } else {
                    List {
                        if !model.favoriteFolders.isEmpty {
                            Section("Папки") {
                                ForEach(model.favoriteFolders) { folder in
                                    NavigationLink(value: folder) {
                                        Label {
                                            Text(folder.name)
                                        } icon: {
                                            Text(folder.emoji).font(.title3)
                                        }
                                    }
                                }
                            }
                        }
                        if !model.favorites.isEmpty {
                            Section("Картины") {
                                ForEach(model.favorites) { work in
                                    NavigationLink(value: work.id) {
                                        HStack(spacing: 14) {
                                            ArtworkImage(artwork: work, width: 843, pipeline: model.images,
                                                         offline: model.offline)
                                                .frame(width: 64, height: 58)
                                                .background(.quaternary)
                                                .accessibilityHidden(true)
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(work.title)
                                                    .font(.headline)
                                                    .lineLimit(nil)
                                                    .fixedSize(horizontal: false, vertical: true)
                                                Text(work.author).font(.subheadline).foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                    .accessibilityIdentifier("favorite-row-\(work.id)")
                                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                        Button {
                                            if model.favoriteFolders.isEmpty {
                                                showingNoFolders = true
                                            } else {
                                                artworkForFolder = work
                                            }
                                        } label: {
                                            Image(systemName: "folder")
                                        }
                                        .tint(.indigo)
                                        .accessibilityLabel("Добавить в папку")
                                    }
                                    .swipeActions {
                                        Button("Удалить", role: .destructive) { model.toggleFavorite(work) }
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Избранное")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Новая папка", systemImage: "plus") { showingFolderEditor = true }
                        .accessibilityIdentifier("create-favorite-folder")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .navigationDestination(for: String.self) { id in
                if let artwork = model.favorites.first(where: { $0.id == id })
                    ?? model.artworks.first(where: { $0.id == id }) {
                    GeometryReader { geometry in
                        ArtworkCard(artwork: artwork, width: 843, imageHeight: max(170, geometry.size.height * 0.48),
                                    model: model, showImage: { viewer = artwork })
                    }
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .navigationDestination(for: FavoriteFolder.self) { folder in
                FavoriteFolderView(model: model, folder: folder)
            }
        }
        .sheet(isPresented: $showingFolderEditor) {
            FavoriteFolderEditor { name, emoji in
                model.createFavoriteFolder(name: name, emoji: emoji)
                showingFolderEditor = false
            }
        }
        .fullScreenCover(item: $viewer) { work in
            ArtworkViewer(artwork: work, width: galleryWidth, pipeline: model.images)
        }
        .sheet(item: $artworkForFolder) { artwork in
            FavoriteFolderPicker(model: model, artwork: artwork)
        }
        .alert("Папок нет", isPresented: $showingNoFolders) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Создайте папку кнопкой + в левом верхнем углу.")
        }
    }

}

private struct FavoriteFolderPicker: View {
    let model: GalleryModel
    let artwork: Artwork
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.favoriteFolders) { folder in
                    Button {
                        model.addFavorite(artwork, to: folder)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Text(folder.emoji).font(.title3)
                            Text(folder.name).foregroundStyle(.primary)
                            Spacer()
                            if folder.artworkIDs.contains(artwork.id) {
                                Image(systemName: "checkmark").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(folder.artworkIDs.contains(artwork.id))
                }
            }
            .navigationTitle("Добавить в папку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}

private struct FavoriteFolderView: View {
    let model: GalleryModel
    let folder: FavoriteFolder

    var body: some View {
        let artworks = model.artworks(in: folder)
        Group {
            if artworks.isEmpty {
                ContentUnavailableView("В папке пока нет картин", systemImage: "folder",
                                       description: Text("Добавьте сюда сохранённые произведения."))
            } else {
                List {
                    ForEach(artworks) { artwork in
                        NavigationLink(value: artwork.id) {
                            HStack(spacing: 14) {
                                ArtworkImage(artwork: artwork, width: 843, pipeline: model.images, offline: model.offline)
                                    .frame(width: 64, height: 58)
                                    .background(.quaternary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(artwork.title).font(.headline)
                                    Text(artwork.author).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .swipeActions {
                            Button("Убрать из папки", role: .destructive) {
                                model.removeFavorite(artwork, from: folder)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("\(folder.emoji) \(folder.name)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FavoriteFolderEditor: View {
    let save: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var emoji = "📁"

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название папки", text: $name)
                    .textInputAutocapitalization(.sentences)
                TextField("Смайлик", text: $emoji)
                    .onChange(of: emoji) { _, value in
                        emoji = String(value.prefix(1))
                    }
            }
            .navigationTitle("Новая папка")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Создать") {
                        save(name.trimmingCharacters(in: .whitespacesAndNewlines),
                             emoji.isEmpty ? "📁" : emoji)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
