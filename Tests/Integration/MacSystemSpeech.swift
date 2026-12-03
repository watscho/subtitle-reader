import AppKit
import SwiftUI
import Vision
@testable import ReaderCore

@main @MainActor
struct MacSystemSpeechCheck {
    static func main() async throws {
        _ = NSApplication.shared
        let suite = "MacSystemSpeech-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let process: VoiceProcess
        if let path = ProcessInfo.processInfo.environment["SUBTITLE_TEST_APP"] {
            let bundle = Bundle(url: URL(fileURLWithPath: path))!
            process = VoiceProcess(.macos, installedModels: nil, developmentRuntime: root,
                                   script: bundle.url(forAuxiliaryExecutable: "MacSpeechWorker"))
        } else { process = VoiceProcess(.macos) }
        defer { process.unload() }
        let voice = SubtitleVoice(processes: [.macos: process])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        precondition(voice.availableSpeakers == MacSystemVoices.speakers, "Native helper must ship with the app")
        let installed = voice.availableSpeakers
        let english = installed.filter { $0.language == .english }
        let menu = MacSystemVoices.menuChoices(installed, keeping: nil)
        let short = menu.filter { $0.language == .english }
        precondition(short.count <= 3 && (english.isEmpty == short.isEmpty))
        precondition(menu.filter { $0.language == .russian } == installed.filter { $0.language == .russian })
        for name in ["Samantha", "Daniel", "Tessa"] {
            let hasVoice = english.contains { $0.title.contains(" · " + name + " (") }
            if hasVoice { precondition(short.filter { $0.title.contains(" · " + name + " (") }.count == 1) }
        }
        if let hidden = english.first(where: { !short.contains($0) }) {
            reader.setSpeaker(hidden)
            let stored = GameWorkspace.load(from: defaults).active.settings
            precondition(stored.resolve(with: installed).englishSpeaker == hidden)
            precondition(MacSystemVoices.menuChoices(installed, keeping: stored.englishVoiceID).contains(hidden))
            precondition(!MacSystemVoices.menuChoices(installed, keeping: short.first?.rawValue).contains(hidden))
        }
        precondition(MacSystemVoices.menuChoices([.heart, .kseniya], keeping: nil) == [.heart, .kseniya])
        print("English system voice menu: " + short.map(\.title).joined(separator: ", "))
        for ui in AppLanguage.allCases {
            guard let speaker = voice.availableSpeakers.first(where: { $0.language == ui }) else {
                print("SKIP system speech for " + ui.rawValue + " (no installed voice)")
                continue
            }
            reader.setInterfaceLanguage(ui)
            reader.setSpeaker(speaker)
            let reopened = GameWorkspace.load(from: defaults).active.settings.resolve(with: voice.availableSpeakers)
            precondition(reopened.speaker(for: ui) == speaker)
            let request = DialogueAudioRequest(text: ui.text("Hello, Jason.", "Привет, Люсия."), speaker: speaker)
            let key = try await voice.naturalCacheKey(for: request)
            let url = root.appending(path: key + ".pcm")
            try await voice.renderCachedAudio(request, to: url)
            let recording = try DialogueAudioFile.Reader(url)
            var frames = 0
            var nonzero = false
            while let packet = try recording.next() {
                precondition((8000...96000).contains(packet.rate))
                frames += packet.data.count / 2
                nonzero = nonzero || packet.data.contains(where: { $0 != 0 })
            }
            precondition(nonzero && frames > 1000)
            let error: BilingualText? = await withCheckedContinuation { continuation in
                voice.speak(request.text, speaker: speaker, settings: VoiceSettings(), speed: 1) {
                    continuation.resume(returning: $0)
                }
            }
            if let error { throw error }
            let hosting = NSHostingView(rootView: ReaderVoiceGroup(reader: reader).padding().frame(width: 800))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 190),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = hosting
            window.isReleasedWhenClosed = false
            window.orderFrontRegardless()
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            window.display()
            let bounds = hosting.bounds
            let bitmap = hosting.bitmapImageRepForCachingDisplay(in: bounds)!
            hosting.cacheDisplay(in: bounds, to: bitmap)
            let recognize = VNRecognizeTextRequest()
            recognize.recognitionLanguages = [ui == .english ? "en-US" : "ru-RU", ui == .english ? "ru-RU" : "en-US"]
            try VNImageRequestHandler(cgImage: bitmap.cgImage!).perform([recognize])
            let labels = (recognize.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            window.close()
            guard labels.localizedCaseInsensitiveContains("macOS"),
                  labels.localizedCaseInsensitiveContains(ui.text("English voice", "Русский голос")) else {
                throw NSError(domain: "SystemSpeechUI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unexpected voice rows: " + labels])
            }
            print("PASS " + speaker.title + " (" + String(frames) + " frames), live playback and recording. UI: " + labels)
        }
    }
}
