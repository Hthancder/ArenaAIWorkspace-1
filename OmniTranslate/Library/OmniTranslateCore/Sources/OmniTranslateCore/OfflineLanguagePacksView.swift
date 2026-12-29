//
//  OfflineLanguagePacksView.swift
//  OmniTranslateCore
//

import SwiftUI
import UIKit

public struct OmniTranslateOfflinePacksView: View {
    @ObservedObject private var offline = OfflineTranslationManager.shared
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var customSource: String = "English"
    @State private var customTarget: String = "Vietnamese"
    @State private var customSpecs: [OfflineLanguagePackSpec] = []
    @State private var testInput: String = "Start Game"
    @State private var testOutput: String = ""
    @State private var testTargetLanguage: String = OmniTranslateConfig.shared.settings.defaultTargetLanguage
    @State private var statusBanner: String?

    public init() {}

    private var allDisplaySpecs: [OfflineLanguagePackSpec] {
        var list = OfflineTranslationManager.recommendedPairs
        var seen = Set(list.map(\.id))

        for pack in offline.downloadedPacks {
            let spec = OfflineLanguagePackSpec(sourceLanguage: pack.sourceLanguage, targetLanguage: pack.targetLanguage)
            if seen.insert(spec.id).inserted {
                list.append(spec)
            }
        }
        for spec in customSpecs {
            if seen.insert(spec.id).inserted {
                list.append(spec)
            }
        }
        return list
    }

    public var body: some View {
        Form {
            Section(
                header: Text("Connection & Offline Storage"),
                footer: Text("Packs download in 16 resumable chunks. If Wi-Fi or cellular drops mid-download, progress is saved to disk and resumes automatically when connectivity returns.")
            ) {
                HStack(spacing: 10) {
                    Image(systemName: offline.isNetworkAvailable ? "wifi" : "wifi.slash")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(offline.isNetworkAvailable ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offline.isNetworkAvailable ? "Network Connected" : "Offline Mode")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            offline.isNetworkAvailable
                                ? "Ready to download or update bilingual packs."
                                : "Using downloaded packs & offline memory. Waiting downloads resume automatically on reconnect."
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)

                HStack {
                    Label("Downloaded Packs", systemImage: "internaldrive")
                    Spacer()
                    Text("\(offline.downloadedPacks.count) · \(formattedBytes(offline.totalStorageBytes))")
                        .foregroundColor(.secondary)
                        .font(.subheadline)
                }

                HStack {
                    Label("Offline Translation Memory", systemImage: "brain.head.profile")
                    Spacer()
                    Text("\(offline.cachedMemoryCount) / 4000 phrases")
                        .foregroundColor(.secondary)
                        .font(.subheadline)
                }

                if offline.cachedMemoryCount > 0 {
                    Button(role: .destructive) {
                        offline.clearMemoryCache()
                        statusBanner = "Cleared learned offline translation memory."
                    } label: {
                        Label("Clear Offline Translation Memory", systemImage: "trash")
                    }
                }
            }

            Section(
                header: Text("Engine Routing"),
                footer: Text("In Auto mode, OmniTranslate automatically switches to your downloaded offline packs whenever your device goes offline. Reverse lookup (e.g. Vietnamese ↔ English) and pivot lookup are also supported.")
            ) {
                Toggle("Use Offline Pack as Primary Engine", isOn: Binding(
                    get: { config.settings.engineKind == .offlinePack },
                    set: { on in
                        config.update {
                            $0.engineKind = on ? .offlinePack : .auto
                        }
                        statusBanner = on
                            ? "Primary engine set to Offline Language Pack."
                            : "Primary engine restored to Auto."
                    }
                ))

                Toggle("Fallback to Offline Pack on Error", isOn: Binding(
                    get: { config.settings.fallbackEngine == .offlinePack },
                    set: { on in
                        config.update {
                            $0.fallbackEngine = on ? .offlinePack : .googleFree
                        }
                        statusBanner = on
                            ? "Offline Pack set as fallback engine."
                            : "Fallback engine set to Google Translate (Free)."
                    }
                ))
            }

            Section(
                header: Text("Downloaded & Recommended Packs"),
                footer: Text("Each pack includes a built-in starter lexicon plus 16 LZFSE-compressed dictionary chunks shared across apps.")
            ) {
                let enVi = OfflineLanguagePackSpec(sourceLanguage: "English", targetLanguage: "Vietnamese")
                let viEn = OfflineLanguagePackSpec(sourceLanguage: "Vietnamese", targetLanguage: "English")
                if !offline.status(for: enVi).isDownloaded || !offline.status(for: viEn).isDownloaded {
                    Button {
                        if !offline.status(for: enVi).isDownloaded && !offline.status(for: enVi).isActiveDownload {
                            offline.startOrResumeDownload(for: enVi)
                        }
                        if !offline.status(for: viEn).isDownloaded && !offline.status(for: viEn).isActiveDownload {
                            offline.startOrResumeDownload(for: viEn)
                        }
                        statusBanner = "Downloading English ↔ Vietnamese offline packs."
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.doc.fill")
                                .foregroundColor(.mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Quick Download: English ↔ Vietnamese")
                                    .font(.subheadline.weight(.semibold))
                                Text("Install bidirectional English & Vietnamese offline packs")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                ForEach(allDisplaySpecs) { spec in
                    packRow(for: spec)
                }
            }

            Section(
                header: Text("Download Custom Language Pair"),
                footer: Text("Select any source and target language (e.g. English ↔ Vietnamese) to build an offline pack.")
            ) {
                Picker("Source Language", selection: $customSource) {
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Picker("Target Language", selection: $customTarget) {
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Button {
                    let spec = OfflineLanguagePackSpec(sourceLanguage: customSource, targetLanguage: customTarget)
                    if !customSpecs.contains(spec) {
                        customSpecs.append(spec)
                    }
                    offline.startOrResumeDownload(for: spec)
                    statusBanner = "Queued offline pack: \(spec.displayTitle)"
                } label: {
                    Label("Download \(customSource) → \(customTarget)", systemImage: "arrow.down.circle.fill")
                }
                .disabled(
                    OfflineTranslationManager.normalizedLanguageCode(for: customSource)
                        == OfflineTranslationManager.normalizedLanguageCode(for: customTarget)
                )
            }

            Section(
                header: Text("Offline Translation Test"),
                footer: Text("Verify offline pack & translation memory lookup locally without using the internet.")
            ) {
                Picker("Test Target Language", selection: $testTargetLanguage) {
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }
                TextField("Phrase to test (e.g. Start Game, Inventory)", text: $testInput)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let res = offline.translateBatch(items: [testInput], targetLanguage: testTargetLanguage)
                    switch res {
                    case let .success(arr):
                        testOutput = arr.first ?? ""
                    case let .failure(err):
                        testOutput = "Error: \(err.localizedDescription)"
                    }
                } label: {
                    Label("Run Offline Test", systemImage: "play.circle.fill")
                }
                .disabled(testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !testOutput.isEmpty {
                    Text(testOutput)
                        .font(.subheadline)
                        .foregroundColor(testOutput.hasPrefix("Error:") ? .red : .green)
                }
            }

            if let statusBanner {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
            }
        }
        .navigationTitle("Offline Language Packs")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: statusBanner) { newValue in
            // Transient feedback: auto-clear after a few seconds unless a newer message replaced it.
            guard let newValue else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                if statusBanner == newValue { statusBanner = nil }
            }
        }
        .onAppear {
            offline.reloadAll()
            offline.resumeWaitingDownloadsIfOnline()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            offline.reloadAll()
            offline.resumeWaitingDownloadsIfOnline()
        }
    }

    @ViewBuilder
    private func packRow(for spec: OfflineLanguagePackSpec) -> some View {
        let status = offline.status(for: spec)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.displayTitle)
                        .font(.subheadline.weight(.semibold))
                    statusSubtitle(status, spec: spec)
                }
                Spacer()
                actionButtons(for: spec, status: status)
            }

            if case .downloading = status {
                ProgressView(value: status.progressFraction)
                    .progressViewStyle(.linear)
                    .tint(.blue)
            } else if case .paused = status {
                ProgressView(value: status.progressFraction)
                    .progressViewStyle(.linear)
                    .tint(.gray)
            } else if case .waitingForNetwork = status {
                ProgressView(value: status.progressFraction)
                    .progressViewStyle(.linear)
                    .tint(.orange)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func statusSubtitle(_ status: OfflinePackStatus, spec: OfflineLanguagePackSpec) -> some View {
        switch status {
        case .notDownloaded:
            Text("Not downloaded")
                .font(.caption)
                .foregroundColor(.secondary)
        case let .downloading(done, total, entries):
            let pct = total > 0 ? Int((Double(done) / Double(total)) * 100) : 0
            Text("Downloading \(pct)% (\(done)/\(total)) · \(entries) entries")
                .font(.caption)
                .foregroundColor(.blue)
        case let .paused(done, total, entries):
            let pct = total > 0 ? Int((Double(done) / Double(total)) * 100) : 0
            Text("Paused at \(pct)% (\(done)/\(total)) · \(entries) entries")
                .font(.caption)
                .foregroundColor(.secondary)
        case let .waitingForNetwork(done, total, _):
            let pct = total > 0 ? Int((Double(done) / Double(total)) * 100) : 0
            Text("Waiting for network (\(pct)% · \(done)/\(total)) — auto-resumes")
                .font(.caption)
                .foregroundColor(.orange)
        case let .downloaded(entries, byteSize, _):
            let enabled = offline.isPackEnabled(for: spec)
            Text("\(enabled ? "Active" : "Disabled") · \(entries) entries · \(formattedBytes(byteSize))")
                .font(.caption)
                .foregroundColor(enabled ? .green : .secondary)
        case let .failed(done, total, message):
            Text("Interrupted at \(done)/\(total): \(message)")
                .font(.caption)
                .foregroundColor(.red)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func actionButtons(for spec: OfflineLanguagePackSpec, status: OfflinePackStatus) -> some View {
        switch status {
        case .notDownloaded:
            Button {
                offline.startOrResumeDownload(for: spec)
            } label: {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.system(size: 16, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Download \(spec.displayTitle)")

        case .downloading:
            HStack(spacing: 12) {
                Button {
                    offline.pauseDownload(for: spec)
                } label: {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(.orange)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Pause download")

                Button(role: .destructive) {
                    offline.cancelDownload(for: spec)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(.red)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancel download")
            }

        case .paused, .waitingForNetwork, .failed:
            HStack(spacing: 12) {
                Button {
                    offline.startOrResumeDownload(for: spec)
                } label: {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(.blue)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Resume download")

                Button(role: .destructive) {
                    offline.cancelDownload(for: spec)
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(.red)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Discard partial download")
            }

        case .downloaded:
            let enabled = offline.isPackEnabled(for: spec)
            HStack(spacing: 12) {
                Button {
                    offline.setPackEnabled(!enabled, for: spec)
                    statusBanner = enabled
                        ? "Disabled \(spec.displayTitle) (kept on disk)."
                        : "Enabled \(spec.displayTitle)."
                } label: {
                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundColor(enabled ? .green : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(enabled ? "Disable \(spec.displayTitle)" : "Enable \(spec.displayTitle)")

                Button {
                    offline.startOrResumeDownload(for: spec)
                    statusBanner = "Updating \(spec.displayTitle)..."
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.blue)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Update \(spec.displayTitle)")

                Button(role: .destructive) {
                    offline.deletePack(for: spec)
                    statusBanner = "Deleted \(spec.displayTitle)."
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15))
                        .foregroundColor(.red)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(spec.displayTitle)")
            }
        }
    }

    private func formattedBytes(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }
}
