import SwiftUI

struct WallhavenSearchView: View {
    var storageRevision = 0
    @State private var query = ""
    @State private var submitted = ""
    @State private var options = Wallhaven.SearchOptions(sorting: .random, seed: Wallhaven.makeRandomSeed())
    @State private var page: Wallhaven.Page?
    @State private var message = ""
    @State private var task: Task<Void, Never>?
    @State private var downloading: String?
    @State private var didAutoLoad = false
    @State private var fileToDelete: (id: String, url: URL)?
    @State private var localFiles: [String: URL] = [:]
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var displays = ScreenObserver.shared
    @ObservedObject private var settings = ScreenSettingsStore.shared
    @Environment(\.theme) private var theme

    private let quickTopics = ["nature", "cyberpunk", "anime", "space", "minimal", "sci-fi"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("SearchPrivacy")).font(.callout).foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField(L("SearchHint"), text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if options.sorting == .random {
                            options.seed = Wallhaven.makeRandomSeed()
                        }
                        search(pageNumber: 1, useSubmitted: false)
                    }
                if task != nil {
                    if page != nil && downloading == nil { ProgressView().controlSize(.small) }
                    Button(L("Cancel")) { cancel() }
                } else {
                    Button {
                        shuffleRandom()
                    } label: {
                        Label(L("ShuffleRandom"), systemImage: "shuffle")
                    }
                    .controlSize(.regular)
                    .help(L("ShuffleRandom"))

                    Button(L("SearchOnline")) {
                        if options.sorting == .random {
                            options.seed = Wallhaven.makeRandomSeed()
                        }
                        search(pageNumber: 1, useSubmitted: false)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            // 筛选栏
            HStack(spacing: 10) {
                Picker(L("Sort"), selection: $options.sorting) {
                    Text(L("SortRandom")).tag(Wallhaven.SearchOptions.Sorting.random)
                    Text(L("SortToplist")).tag(Wallhaven.SearchOptions.Sorting.toplist)
                    Text(L("SortRelevance")).tag(Wallhaven.SearchOptions.Sorting.relevance)
                    Text(L("SortLatest")).tag(Wallhaven.SearchOptions.Sorting.dateAdded)
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)

                Picker(L("Resolution"), selection: $options.atleast) {
                    Text(L("AnyResolution")).tag(Wallhaven.SearchOptions.Resolution.any)
                    Text(verbatim: "1080p+").tag(Wallhaven.SearchOptions.Resolution.fhd)
                    Text(verbatim: "1440p+").tag(Wallhaven.SearchOptions.Resolution.qhd)
                    Text(verbatim: "4K+").tag(Wallhaven.SearchOptions.Resolution.uhd)
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)

                Picker(L("AspectRatio"), selection: $options.ratios) {
                    Text(L("AnyRatio")).tag(Wallhaven.SearchOptions.AspectRatio.any)
                    Text(verbatim: "16:9").tag(Wallhaven.SearchOptions.AspectRatio.r16x9)
                    Text(verbatim: "16:10").tag(Wallhaven.SearchOptions.AspectRatio.r16x10)
                    Text(verbatim: "21:9").tag(Wallhaven.SearchOptions.AspectRatio.r21x9)
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)

                Spacer()

                if let directory = Wallhaven.directory, FileManager.default.fileExists(atPath: directory.path) {
                    Button(L("ShowDownloads")) { NSWorkspace.shared.open(directory) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }

            // 快捷推荐与主题标签
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    presetChip(title: L("SortRandom"), systemImage: "shuffle", isActive: submitted.isEmpty && options.sorting == .random) {
                        shuffleRandom()
                    }
                    presetChip(title: L("SortToplist"), systemImage: "flame", isActive: submitted.isEmpty && options.sorting == .toplist) {
                        browsePreset(.toplist)
                    }
                    presetChip(title: L("SortLatest"), systemImage: "clock", isActive: submitted.isEmpty && options.sorting == .dateAdded) {
                        browsePreset(.dateAdded)
                    }

                    Divider().frame(height: 16)

                    ForEach(quickTopics, id: \.self) { topic in
                        Button {
                            query = topic
                            options.sorting = .relevance
                            search(pageNumber: 1, useSubmitted: false)
                        } label: {
                            Text(topic.capitalized)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    submitted.lowercased() == topic ? AnyShapeStyle(theme.accent.opacity(0.18)) : theme.controlBackground,
                                    in: Capsule()
                                )
                                .foregroundStyle(submitted.lowercased() == topic ? theme.accent : theme.primaryText)
                        }
                        .buttonStyle(.plain)
                        .disabled(task != nil)
                    }
                }
            }

            if !message.isEmpty && page != nil {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }

            if let page {
                HStack {
                    Text(submitted.isEmpty ? activeSortingTitle : submitted)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button { search(pageNumber: page.meta.current_page - 1, useSubmitted: true) } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(page.meta.current_page <= 1)
                    Text(verbatim: "\(page.meta.current_page) / \(max(1, page.meta.last_page))")
                        .font(.caption.monospacedDigit())
                    Button { search(pageNumber: page.meta.current_page + 1, useSubmitted: true) } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(page.meta.current_page >= page.meta.last_page)
                }
                .disabled(task != nil)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                    ForEach(page.data) { item in
                        let localFile = localFiles[item.id]
                        let saved = localFile != nil
                        VStack(alignment: .leading, spacing: 8) {
                            ZStack(alignment: .topTrailing) {
                                WallhavenThumbnail(url: item.thumbs.preferred)
                                    .aspectRatio(16 / 9, contentMode: .fill)
                                    .clipped()
                                Text(verbatim: item.resolution)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                                    .padding(6)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: DownloadStorageManager.formatBytes(Int64(item.file_size)))
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                    Link(L("SourcePage") + " ↗", destination: item.source)
                                        .font(.caption)
                                }
                                Spacer()
                                if downloading == item.id {
                                    ProgressView().controlSize(.small)
                                } else if saved, let file = localFile {
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([file])
                                    } label: {
                                        Image(systemName: "folder")
                                    }
                                    .controlSize(.small)
                                    .help(L("RevealInFinder"))
                                    .accessibilityLabel(L("RevealInFinder"))

                                    Button(role: .destructive) {
                                        fileToDelete = (id: item.id, url: file)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .controlSize(.small)
                                    .help(L("DeleteFile"))
                                    .accessibilityLabel(L("DeleteFile"))

                                    Button(L("Apply")) { apply(file) }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                } else {
                                    Button(L("SaveWallpaper")) { save(item) }
                                        .disabled(task != nil)
                                        .controlSize(.small)
                                }
                            }
                        }
                        .padding(10)
                        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
                    }
                }
            } else if task != nil {
                ProgressView()
                    .progressViewStyle(.circular)
                    .accessibilityLabel(L("WallhavenLoadingRandom"))
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else if !message.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 28))
                        .foregroundStyle(theme.secondaryText)
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(theme.secondaryText)
                    Button(L("Retry")) {
                        search(pageNumber: 1, useSubmitted: false)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
                .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
            }
        }
        .onAppear {
            if !didAutoLoad && page == nil && task == nil {
                didAutoLoad = true
                dlog("Auto-loading Wallhaven random recommendations on tab open")
                search(pageNumber: 1, useSubmitted: false)
            }
        }
        .onChange(of: storageRevision) {
            if let page { refreshLocalFiles(page) }
        }
        .onDisappear { cancel() }
        .confirmationDialog(
            L("DeleteDownloadTitle"),
            isPresented: Binding(
                get: { fileToDelete != nil },
                set: { if !$0 { fileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("DeleteFile"), role: .destructive) {
                if let target = fileToDelete {
                    fileToDelete = nil
                    let ok = MediaStores.deleteManagedDownload(at: target.url)
                    if ok {
                        localFiles[target.id] = nil
                    } else {
                        message = L("LocationChangeFailed")
                    }
                }
            }
            Button(L("Cancel"), role: .cancel) {
                fileToDelete = nil
            }
        } message: {
            Text(String(format: L("DeleteDownloadMessage"), fileToDelete?.url.lastPathComponent ?? ""))
        }
    }

    private var activeSortingTitle: String {
        switch options.sorting {
        case .random: return L("WallhavenRandomTitle")
        case .toplist: return L("SortToplist")
        case .dateAdded: return L("SortLatest")
        case .relevance: return L("SortRelevance")
        case .views: return L("SortToplist")
        case .favorites: return L("SortToplist")
        }
    }

    private func presetChip(title: String, systemImage: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(isActive ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    isActive ? AnyShapeStyle(theme.accent.opacity(0.18)) : theme.controlBackground,
                    in: Capsule()
                )
                .foregroundStyle(isActive ? theme.accent : theme.primaryText)
        }
        .buttonStyle(.plain)
        .disabled(task != nil)
    }

    private func shuffleRandom() {
        dlog("Shuffling Wallhaven random recommendations")
        query = ""
        options.sorting = .random
        options.seed = Wallhaven.makeRandomSeed()
        search(pageNumber: 1, useSubmitted: false)
    }

    private func browsePreset(_ sorting: Wallhaven.SearchOptions.Sorting) {
        dlog("Switching Wallhaven preset to \(sorting.rawValue)")
        query = ""
        options.sorting = sorting
        if sorting != .random { options.seed = nil }
        search(pageNumber: 1, useSubmitted: false)
    }

    private func refreshLocalFiles(_ page: Wallhaven.Page) {
        dlog("Refreshing local files for Wallhaven page \(page.meta.current_page)")
        localFiles = page.data.reduce(into: [:]) { files, item in
            files[item.id] = item.existingLocalFile
        }
    }

    private func cancel() {
        dlog("Cancelling Wallhaven activity")
        task?.cancel()
        task = nil
        downloading = nil
    }

    private func search(pageNumber: Int, useSubmitted: Bool) {
        let term = useSubmitted ? submitted : query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard task == nil else { return }
        if options.sorting == .random && options.seed == nil {
            options.seed = Wallhaven.makeRandomSeed()
        }
        dlog("Starting Wallhaven search page=\(pageNumber) sort=\(options.sorting.rawValue)")
        message = ""
        let currentOptions = options
        task = Task {
            defer { if !Task.isCancelled { task = nil } }
            do {
                let response = try await Wallhaven.search(term, page: pageNumber, options: currentOptions)
                try Task.checkCancellation()
                submitted = term
                if currentOptions.sorting == .random, let serverSeed = response.meta.seed {
                    options.seed = serverSeed
                }
                refreshLocalFiles(response)
                page = response
                if response.data.isEmpty { message = L("SearchEmpty") }
            } catch {
                if !Task.isCancelled { message = L("SearchFailed") }
            }
        }
    }

    private func save(_ item: Wallhaven.Result) {
        dlog("Saving search result \(item.id)")
        let full = String(format: L("LibraryFullSkipped"), library.maxItems, 1)
        guard library.count < library.maxItems || item.existingLocalFile.map({ library.contains(urlString: $0.absoluteString) }) == true
        else { message = full; return }
        message = ""
        downloading = item.id
        task = Task {
            defer { if !Task.isCancelled { task = nil; downloading = nil } }
            do {
                let file = try await Wallhaven.download(item)
                try Task.checkCancellation()
                MediaAccess.saveURLBookmark(for: file)
                if library.add(url: file, contentType: "image") {
                    localFiles[item.id] = file
                } else {
                    message = full
                }
            } catch {
                if !Task.isCancelled { message = L("DownloadFailed") }
            }
        }
    }

    private func apply(_ file: URL) {
        guard let screen = displays.selectedScreen else { return }
        if let leader = settings.activeLeaderID(forScreenID: screen.dv_displayUUID) {
            message = String(format: L("FollowingScreen"),
                             displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        MediaAccess.saveURLBookmark(for: file)
        _ = WallpaperApplier.apply(LibraryItem(url: file, contentType: "image"), to: screen)
        message = L("SceneApplied")
    }
}

private struct WallhavenThumbnail: View {
    let url: URL
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Rectangle().fill(.quaternary).overlay {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else if failed {
                Image(systemName: "photo")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .clipped()
        .task(id: url) {
            do {
                let (data, response) = try await Wallhaven.session.data(from: url)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let thumbnail = NSImage(data: data) else { throw URLError(.cannotDecodeContentData) }
                image = thumbnail
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
