//
//  PackagesView.swift
//  Desktop Video
//
//  社区 Lively / HTML5 离线壁纸包管理页：支持拖放与选择 .zip / .lively / 文件夹导入、
//  安全性检查提示、按包启用内联脚本兼容开关、参数预览、应用到屏幕与安全删除。
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PackagesView: View {
    @ObservedObject private var store = WebPackageStore.shared
    @ObservedObject private var displays = ScreenObserver.shared
    @ObservedObject private var settings = ScreenSettingsStore.shared
    @ObservedObject private var library = LibraryStore.shared
    @Environment(\.theme) private var theme

    @State private var isDropTargeted = false
    @State private var message = ""
    @State private var isErrorMessage = false
    @State private var selectedPackage: InstalledWebPackage?
    @State private var packageToDelete: InstalledWebPackage?
    @State private var inlineWarningPackage: InstalledWebPackage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            dropZone

            if !message.isEmpty {
                Label(message, systemImage: isErrorMessage ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(isErrorMessage ? theme.errorText : theme.secondaryText)
            }

            if store.packages.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text(L("PackagesEmptyTitle"))
                        .font(.headline)
                    Text(L("PackagesEmptyHint"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                    ForEach(store.packages) { pkg in
                        PackageCard(
                            pkg: pkg,
                            isInLibrary: library.contains(urlString: pkg.url.absoluteString),
                            onCustomize: { selectedPackage = pkg },
                            onApply: { apply(pkg) },
                            onToggleInline: { enabled in
                                if enabled {
                                    inlineWarningPackage = pkg
                                } else {
                                    store.setAllowInlineScripts(false, forID: pkg.id)
                                }
                            },
                            onDelete: { packageToDelete = pkg }
                        )
                    }
                }
            }
        }
        .sheet(item: $selectedPackage) { pkg in
            if let screen = displays.selectedScreen {
                InstalledPackageDetailSheet(pkg: pkg, screen: screen)
            }
        }
        .confirmationDialog(
            L("PackageDeleteConfirmTitle"),
            isPresented: Binding(
                get: { packageToDelete != nil },
                set: { if !$0 { packageToDelete = nil } }
            )
        ) {
            Button(L("Delete"), role: .destructive) {
                if let pkg = packageToDelete {
                    let urlString = pkg.url.absoluteString
                    if store.remove(id: pkg.id) {
                        if let libItem = library.items.first(where: { $0.urlString == urlString }) {
                            library.remove(libItem)
                        }
                        isErrorMessage = false
                        message = String(format: L("PackageDeleted"), pkg.title)
                    }
                }
                packageToDelete = nil
            }
            Button(L("Cancel"), role: .cancel) { packageToDelete = nil }
        } message: {
            Text(packageToDelete?.title ?? "")
        }
        .alert(
            L("InlineScriptWarningTitle"),
            isPresented: Binding(
                get: { inlineWarningPackage != nil },
                set: { if !$0 { inlineWarningPackage = nil } }
            )
        ) {
            Button(L("InlineScriptEnable"), role: .destructive) {
                if let pkg = inlineWarningPackage {
                    store.setAllowInlineScripts(true, forID: pkg.id)
                }
                inlineWarningPackage = nil
            }
            Button(L("Cancel"), role: .cancel) { inlineWarningPackage = nil }
        } message: {
            Text(L("InlineScriptWarningMessage"))
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 26))
                .foregroundStyle(isDropTargeted ? theme.accent : theme.secondaryText)
            Text(L("PackageImportHint"))
                .font(.system(size: 13))
                .foregroundStyle(theme.primaryText)
            Text(L("PackageSecurityNote"))
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
            Button {
                choosePackage()
            } label: {
                Label(L("ImportPackageButton"), systemImage: "plus.circle")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background {
            RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
                .strokeBorder(isDropTargeted ? theme.accent : theme.cardBorder,
                              style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: [6, 4]))
                .background(
                    RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
                        .fill(isDropTargeted ? AnyShapeStyle(theme.accent.opacity(0.08)) : theme.controlBackground)
                )
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private func choosePackage() {
        dlog("Opening package import panel")
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.zip, .folder]
        if let livelyType = UTType(filenameExtension: "lively") {
            panel.allowedContentTypes.append(livelyType)
        }
        panel.prompt = L("Open")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importURL(url)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                importURL(url)
            }
        }
        return true
    }

    private func importURL(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try WebPackageImporter.importPackage(from: url)
            if store.add(result.installed) {
                isErrorMessage = false
                if result.installed.hasInlineScripts {
                    message = String(format: L("PackageImportedInlineNotice"), result.installed.title)
                } else {
                    message = String(format: L("PackageImported"), result.installed.title)
                }
            }
        } catch {
            errorLog("Package import failed: \(error.localizedDescription)")
            isErrorMessage = true
            message = "\(L("PackageImportFailed")): \(error.localizedDescription)"
        }
    }

    private func apply(_ pkg: InstalledWebPackage) {
        guard let screen = displays.selectedScreen else { return }
        if let leader = settings.activeLeaderID(forScreenID: screen.dv_displayUUID) {
            isErrorMessage = false
            message = String(format: L("FollowingScreen"),
                             displays.screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader)
            return
        }
        let saved = library.add(url: pkg.url, contentType: "web")
        _ = WallpaperApplier.apply(LibraryItem(url: pkg.url, contentType: "web"), to: screen)
        isErrorMessage = false
        message = saved ? L("SceneApplied") : String(format: L("LibraryFullSkipped"), library.maxItems, 1)
    }
}

private struct PackageCard: View {
    let pkg: InstalledWebPackage
    let isInLibrary: Bool
    let onCustomize: () -> Void
    let onApply: () -> Void
    let onToggleInline: (Bool) -> Void
    let onDelete: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbURL = WebPackageStore.shared.thumbnailURL(for: pkg),
                       let image = NSImage(contentsOf: thumbURL) {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.16, blue: 0.28), Color(red: 0.28, green: 0.20, blue: 0.44)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fill)
                .clipped()

                HStack(spacing: 6) {
                    if pkg.hasInlineScripts && !pkg.allowInlineScripts {
                        Text(L("InlineScriptBadge"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.9), in: Capsule())
                    }
                    if isInLibrary {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white, Color.accentColor)
                    }
                }
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: pkg.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(verbatim: [pkg.author, pkg.license, DownloadStorageManager.formatBytes(pkg.sizeBytes)]
                    .compactMap { $0?.isEmpty == false ? $0 : nil }
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }

            if pkg.hasInlineScripts {
                Toggle(L("AllowInlineScripts"), isOn: Binding(
                    get: { pkg.allowInlineScripts },
                    set: { onToggleInline($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption)
            }

            HStack(spacing: 8) {
                Button(L("Customize"), action: onCustomize)
                    .controlSize(.small)
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help(L("Delete"))
                Button(L("Apply"), action: onApply)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
    }
}

private struct InstalledPackageDetailSheet: View {
    let pkg: InstalledWebPackage
    let screen: NSScreen
    @Environment(\.dismiss) private var dismiss
    @State private var document = LivelyPropertiesDocument()
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: pkg.title).font(.headline)
                    if let meta = [pkg.author, pkg.license].compactMap({ $0?.isEmpty == false ? $0 : nil }).joined(separator: " · ") as String?, !meta.isEmpty {
                        Text(verbatim: meta).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(L("Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if let webPkg = WebPackageStore.shared.package(forURL: pkg.url) {
                WebPackageLivePreview(
                    package: webPkg,
                    allowInlineScripts: pkg.allowInlineScripts,
                    values: document
                )
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if !document.properties.isEmpty {
                LivelyPropertiesPanel(
                    document: $document,
                    onChange: { _, _ in message = "" },
                    onReset: { message = "" },
                    localizedLabels: false
                )
            }

            HStack {
                Text(message).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("Apply")) {
                    WebPackageStore.shared.saveDocument(document, forID: pkg.id, screenID: screen.dv_displayUUID)
                    let saved = LibraryStore.shared.add(url: pkg.url, contentType: "web")
                    _ = WallpaperApplier.apply(LibraryItem(url: pkg.url, contentType: "web"), to: screen)
                    message = saved ? L("SceneApplied") : String(format: L("LibraryFullSkipped"), LibraryStore.shared.maxItems, 1)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            if let webPkg = WebPackageStore.shared.package(forURL: pkg.url) {
                document = WebPackageStore.shared.loadDocument(for: webPkg, screenID: screen.dv_displayUUID)
            }
        }
    }
}
