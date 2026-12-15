import AppKit
import SwiftUI
@testable import ReaderCore

@main @MainActor
struct CharacterRosterUICheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            do { try await run(); exit(0) }
            catch { print(error); exit(1) }
        }
        app.run()
    }

    private static func attribute(_ e: AXUIElement, _ key: String) -> Any? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(e, key as CFString, &value)
        return value
    }

    private static func find(_ matches: (String) -> Bool) -> AXUIElement? {
        func walk(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            if ["AXIdentifier", "AXTitle", "AXValue", "AXDescription"].contains(where: { key in
                (attribute(e, key) as? String).map(matches) == true
            }) { return e }
            if depth < 22 {
                for child in attribute(e, "AXChildren") as? [AXUIElement] ?? [] {
                    if let hit = walk(child, depth + 1) { return hit }
                }
            }
            return nil
        }
        for window in attribute(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement] ?? [] {
            if let result = walk(window, 0) { return result }
        }
        return nil
    }

    private static func run() async throws {
        let suite = "CharacterRosterUI-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        if let fixture = ProcessInfo.processInfo.environment["SUBTITLE_TEST_ROSTER_WORKSPACE"] {
            defaults.set(try Data(contentsOf: URL(fileURLWithPath: fixture)), forKey: GameWorkspace.key)
        }
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: SubtitleVoice(processes: [.macos: VoiceProcess(.macos)]))
        let game = reader.activeGame
        var owners: [AppLanguage: String] = [:]
        for ui in AppLanguage.allCases {
            owners[ui] = try reader.ensureDialogueCharacter(named: "Tip Dollaz", language: ui, profileID: game.id)
            _ = try reader.ensureDialogueCharacter(named: ui.text("The Dimez", "Dimez"), language: ui, profileID: game.id)
            reader.setCharacterPlayback(.muted, id: owners[ui]!)
            reader.setCharacterGender(.male, id: owners[ui]!)
        }

        for ui in AppLanguage.allCases {
            reader.setInterfaceLanguage(ui)
            let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 900, height: 775),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: CharacterSettingsView(reader: reader))
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(400))
            for gender in CharacterGender.allCases {
                guard let menuButton = find({ $0 == "default-voice-" + gender.rawValue }) else { throw failure("Missing voice menu") }
                var choices = [String]()
                let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                    guard let menu = note.object as? NSMenu else { return }
                    choices = menu.items.map(\.title)
                    DispatchQueue.main.async { menu.cancelTracking() }
                }
                _ = AXUIElementPerformAction(menuButton, "AXPress" as CFString)
                try await Task.sleep(for: .milliseconds(350))
                NotificationCenter.default.removeObserver(observer)
                let expected = reader.availableSpeakers(for: ui).map(\.title)
                let other = reader.availableSpeakers(for: ui == .english ? .russian : .english).map(\.title)
                guard !expected.isEmpty, expected.allSatisfy(choices.contains), !other.contains(where: choices.contains) else {
                    throw failure("Unexpected voice choices: " + choices.joined(separator: ", "))
                }
                print("PASS", ui.rawValue, gender.rawValue, expected.count, "voices in the selected language")
            }
            guard let picker = find({ $0 == "roster-name" }) else { throw failure("Missing name menu") }
            var names = [String]()
            let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                guard let menu = note.object as? NSMenu else { return }
                names = menu.items.map(\.title)
                DispatchQueue.main.async { menu.cancelTracking() }
            }
            _ = AXUIElementPerformAction(picker, "AXPress" as CFString)
            try await Task.sleep(for: .milliseconds(350))
            NotificationCenter.default.removeObserver(token)
            let local = ui.text("Tip Dollaz", "Тип Доллаз"), other = ui.text("Тип Доллаз", "Tip Dollaz")
            guard names.contains(local), names.contains(ui.text("The Dimez", "Даймз")), !names.contains(other) else {
                throw failure("Unexpected name choices: " + names.joined(separator: ", "))
            }
            let help = ui.text("How dialogue priority works", "Как работает приоритет реплик")
            guard let button = find({ $0 == help }) else { throw failure(help) }
            let before = reader.prioritizeCast
            _ = AXUIElementPerformAction(button, "AXPress" as CFString)
            try await Task.sleep(for: .milliseconds(350))
            for text in [ui.text("In Game mode,", "В режиме «Игра»"),
                         ui.text("With priority on,", "Если приоритет включён,"),
                         ui.text("With priority off,", "Если приоритет выключен,")] {
                guard find({ $0.hasPrefix(text) }) != nil else { throw failure("Missing help paragraph: " + text) }
            }
            precondition(reader.prioritizeCast == before)
            print("PASS " + ui.rawValue + " name menu, priority popover and unchanged checkbox")
            window.orderOut(nil)
            let cardWindow = NSWindow(contentRect: NSRect(x: 120, y: 100, width: 900, height: 775),
                                      styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            cardWindow.isReleasedWhenClosed = false
            defer { cardWindow.close() }
            cardWindow.contentView = NSHostingView(rootView: CharacterSettingsView(reader: reader))
            NSApp.activate(ignoringOtherApps: true)
            cardWindow.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(350))
            for width in [700, 900] {
                cardWindow.setContentSize(NSSize(width: width, height: 775))
                try await Task.sleep(for: .milliseconds(150))
                try await checkCard(ui, id: owners[ui]!, window: cardWindow)
            }
        }
        guard let ru = owners[.russian], let en = owners[.english] else { throw failure("Missing owners") }
        precondition(reader.characters.games[game.rosterKey]?[ru]?.matchesName("Тип Доллаз") == true)
        precondition(reader.characters.games[game.rosterKey]?[ru]?.matchesName("Tip Dollaz") == true)
        precondition(reader.resetCharacterSettings(profileID: game.id, language: .russian) > 0)
        precondition(reader.characters.games[game.rosterKey]?[en]?.playback == .muted)
        _ = try reader.removeAllCharacters(profileID: game.id, language: .english)
        precondition(reader.characters.games[game.rosterKey]?[en]?.isHidden == true)
        precondition(reader.characters.games[game.rosterKey]?[ru]?.isHidden == false)
        for ui in AppLanguage.allCases { try await checkBulk(reader, ui: ui) }
    }

    private static func checkBulk(_ reader: Reader, ui: AppLanguage) async throws {
        reader.setVolume(0.42)
        reader.createGame("Group " + ui.rawValue)
        precondition(reader.voiceSettings.volume == 1.3 && reader.voiceSettings.speed(for: .voxcpm2) == 1.15)
        reader.setInterfaceLanguage(ui)
        let game = reader.activeGame
        let ids = try ["Ali", "Bob", "Zed"].map { try reader.ensureDialogueCharacter(named: $0, language: ui, profileID: game.id) }
        let window = NSWindow(contentRect: NSRect(x: 60, y: 40, width: 900, height: 900),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: CharacterSettingsView(reader: reader))
        window.makeKeyAndOrderFront(nil)
        func pause() async throws { try await Task.sleep(for: .milliseconds(250)) }
        // The accessibility tree can still expose the confirmation sheet
        // while the underlying roster is animating back into view.
        func waitForControl(_ name: String) async throws -> AXUIElement {
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline {
                if let control = find({ $0 == name }) { return control }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw failure("Missing roster control: " + name)
        }
        func tickBoth() async throws {
            for id in ids.prefix(2) {
                guard let box = find({ $0 == "character-select-" + id }) else { throw failure("Missing character checkbox") }
                _ = AXUIElementPerformAction(box, "AXPress" as CFString)
                try await pause()
            }
            guard find({ $0 == ui.text("2 selected", "Выбрано 2") }) != nil else { throw failure("Expected two checked characters") }
        }
        func openAction(_ action: String, _ option: String?) async throws {
            let button = try await waitForControl("roster-bulk-actions")
            let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                guard let menu = note.object as? NSMenu else { return }
                let child = menu.item(withTitle: action)?.submenu
                child?.update()
                let target = option == nil ? menu : child
                let index = target?.indexOfItem(withTitle: option ?? action) ?? -1
                DispatchQueue.main.async {
                    menu.cancelTracking()
                    if index >= 0 { target?.performActionForItem(at: index) }
                }
            }
            defer { NotificationCenter.default.removeObserver(token) }
            _ = AXUIElementPerformAction(button, "AXPress" as CFString)
            try await pause()
        }
        func entry(_ id: String) -> GameCharacter { reader.characters.games[game.rosterKey]![id]! }
        func choose(_ action: String, _ option: String? = nil) async throws {
            func snapshot() -> [String] {
                ids.map { id in
                    let e = entry(id)
                    return [e.status.rawValue, e.voiceID ?? "", e.playback?.rawValue ?? ""].joined(separator: "|")
                }
            }
            let before = snapshot()
            for confirm in [false, true] {
                try await openAction(action, option)
                let count = ui.text("Selected characters: 2.", "Выбрано персонажей: 2.")
                let auto = ui.text("Auto", "Авто")
                let expected: String
                switch action {
                case ui.text("Playback", "Озвучка"):
                    expected = ui.text("Set playback to “\(option!)”?", "Выбрать озвучку «\(option!)»?")
                case ui.text("Voice", "Голос") where option == auto:
                    expected = ui.text("Restore automatic voice selection?", "Вернуть автоматический выбор голоса?")
                case ui.text("Voice", "Голос"):
                    expected = ui.text("Assign voice “\(option!)”?", "Назначить голос «\(option!)»?")
                case ui.text("Approve", "Одобрить"):
                    expected = ui.text("Approve the selected names?", "Одобрить выбранные имена?")
                default:
                    expected = ui.text("Ignore the selected names?", "Игнорировать выбранные имена?")
                }
                let label = confirm ? ui.text("Confirm", "Подтвердить") : ui.text("Cancel", "Отмена")
                let button = try await waitForControl(label)
                guard snapshot() == before, find({ $0 == expected }) != nil, find({ $0.hasPrefix(count) }) != nil
                else { throw failure("Missing confirmation for " + expected) }
                _ = AXUIElementPerformAction(button, "AXPress" as CFString)
                try await pause()
                if !confirm {
                    _ = try await waitForControl(ui.text("2 selected", "Выбрано 2"))
                    guard snapshot() == before else {
                        throw failure("Cancellation changed the selected characters")
                    }
                }
            }
        }
        try await pause()
        try await tickBoth()
        try await choose(ui.text("Playback", "Озвучка"), ui.text("Background", "Фон"))
        guard ids.prefix(2).allSatisfy({ entry($0).playback == .background && entry($0).status == .pending }) else { throw failure("Group playback") }
        try await choose(ui.text("Approve", "Одобрить"))
        guard ids.prefix(2).allSatisfy({ entry($0).status == .approved }) else { throw failure("Group approve") }
        guard let tab = find({ $0 == ui.text("Approved · 2", "Одобренные · 2") }) else { throw failure("Missing Approved tab") }
        _ = AXUIElementPerformAction(tab, "AXPress" as CFString)
        try await pause()
        try await tickBoth()
        if let voice = MacSystemVoices.menuChoices(reader.availableSpeakers(for: ui), keeping: nil).first {
            try await choose(ui.text("Voice", "Голос"), voice.title)
            guard ids.prefix(2).allSatisfy({ entry($0).voiceID == voice.rawValue }) else { throw failure("Group voice") }
        }
        try await choose(ui.text("Voice", "Голос"), ui.text("Auto", "Авто"))
        try await choose(ui.text("Ignore", "Игнорировать"))
        guard ids.prefix(2).allSatisfy({ entry($0).status == .blocked && entry($0).voiceID == nil && entry($0).playback == .background }),
              entry(ids[2]).status == .pending, entry(ids[2]).playback == nil, entry(ids[2]).voiceID == nil
        else { throw failure("Group ignore or selection isolation") }
        print("PASS " + ui.rawValue + " four native group actions and untouched unchecked character")
    }

    private static func checkCard(_ ui: AppLanguage, id: String, window: NSWindow) async throws {
        func control(_ key: String) throws -> AXUIElement {
            guard let value = find({ $0 == "character-" + key + "-" + id }) else { throw failure("Missing card control: " + key) }
            return value
        }
        func center(_ key: String) throws -> CGPoint {
            let e = try control(key)
            guard let p = attribute(e, "AXPosition"), let s = attribute(e, "AXSize") else { throw failure("Missing frame: " + key) }
            var origin = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(p as! AXValue, .cgPoint, &origin)
            AXValueGetValue(s as! AXValue, .cgSize, &size)
            return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        }
        let name = try center("select"), gender = try center("gender"), actions = try center("merge")
        let rows = try ["select", "playback", "voice", "lines"].map(center)
        guard abs(name.y - gender.y) < 5, abs(name.y - actions.y) < 5, name.x < gender.x, gender.x < actions.x,
              [ui.text("Merge", "Объединить"), ui.text("Approve", "Одобрить"), ui.text("Ignore", "Игнорировать")].allSatisfy({ title in find { $0 == title } != nil }),
              zip(rows, rows.dropFirst()).allSatisfy({ $0.y < $1.y }) else { throw failure("Wrong card order: " + String(describing: rows)) }
        let checkbox = try control("select")
        guard attribute(checkbox, "AXRole") as? String == "AXCheckBox" else { throw failure("Missing native checkbox") }
        _ = AXUIElementPerformAction(checkbox, "AXPress" as CFString)
        try await Task.sleep(for: .milliseconds(180))
        guard find({ $0 == ui.text("1 selected", "Выбрано 1") }) != nil else { throw failure("Group selection failed") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: " ",
                                            charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) {
                window.sendEvent(event)
            }
        }
        try await Task.sleep(for: .milliseconds(180))
        let afterSpace = try control("select")
        guard (attribute(afterSpace, "AXValue") as? NSNumber)?.boolValue == false, find({ $0 == ui.text("0 selected", "Выбрано 0") }) != nil else { throw failure("Space did not clear selection") }
        print("PASS " + ui.rawValue + " card layout, group selection and Space key")
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "CharacterRosterUI", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
