import Foundation

private extension SubtitleGate {
    mutating func accept(_ text: String, confidence: Float = 1, isFresh: Bool = true,
                         highlightedObjective: String? = nil) -> String? {
        let rows = readFrame(text, confidence: confidence, isFresh: isFresh,
                             highlightedObjective: highlightedObjective).subtitles
        return rows.isEmpty ? nil : rows.map(\.text).joined(separator: "\n")
    }
}

@main
struct SubtitleGateTests {
    static func checkNPCInteractions() {
        let tourist = "Туристка: Мы с тобой знакомы?"
        let lucia = "Лусия: Ага, может..."
        var generic = SubtitleGate(characterProfile: "Generic")
        let dialogue = "Охранник: Кто здесь?"
        _ = generic.readFrame(dialogue, detectSpeakers: true, readNPCName: { "ОХРАННИК" })
        let reply = generic.readFrame(dialogue, detectSpeakers: true, readNPCName: { nil })
        precondition(reply.subtitles.first?.isNPCInteraction == true)
        var gate = SubtitleGate()
        var reads = 0
        let first = gate.readFrame(tourist + "\n" + lucia, confidence: 0.4,
                                   detectSpeakers: true, remotePlay: true, readNPCName: {
            reads += 1
            return "ТУРИСТКА (L2)"
        })
        precondition(first.subtitles.isEmpty && reads == 1)
        func gone() -> String? { preconditionFailure("An existing row must retain its first HUD observation") }
        _ = gate.readFrame(tourist + "\n" + lucia, confidence: 0.4, detectSpeakers: true,
                           remotePlay: true, readNPCName: gone)
        let confirmed = gate.readFrame(tourist + "\n" + lucia, confidence: 0.4, detectSpeakers: true,
                                       remotePlay: true, readNPCName: gone).subtitles
        precondition(confirmed.map(\.isNPCInteraction) == [true, false])
        let another = "Туристка: Куда идём?"
        _ = gate.readFrame(another, detectSpeakers: true, readNPCName: { nil })
        precondition(gate.readFrame(another, detectSpeakers: true, readNPCName: gone).subtitles.first?.isNPCInteraction == false)

        var wrapped = SubtitleGate()
        _ = wrapped.readFrame(tourist, detectSpeakers: true, readNPCName: { "ТУРИСТКА (" })
        let longer = tourist + "\nТолько честно."
        _ = wrapped.readFrame(longer, detectSpeakers: true, readNPCName: gone)
        precondition(wrapped.readFrame(longer, detectSpeakers: true, readNPCName: gone).subtitles.first?.isNPCInteraction == true)
        let full = longer + "\nГовори."
        _ = wrapped.readFrame(full, detectSpeakers: true, readNPCName: gone)
        let addition = wrapped.readFrame(full, detectSpeakers: true, readNPCName: gone).subtitles
        precondition(addition.first?.text == "Говори." && addition.first?.isNPCInteraction == true)

        var anonymous = SubtitleGate()
        func confirm(_ text: String) -> [SubtitleLine] {
            _ = anonymous.readFrame(text, detectSpeakers: true)
            return anonymous.readFrame(text, detectSpeakers: true).subtitles
        }
        let firstPart = confirm("We should leave")
        let middlePart = confirm("We should leave\nbefore it gets")
        let lastPart = confirm("We should leave\nbefore it gets\ndark outside.")
        precondition(firstPart.count == 1 && firstPart[0].occurrenceID != nil)
        precondition(middlePart.first?.occurrenceID == firstPart[0].occurrenceID && middlePart.first?.text == "before it gets")
        precondition(lastPart.first?.occurrenceID == firstPart[0].occurrenceID && lastPart.first?.text == "dark outside.")
        precondition(lastPart.first?.fullDialogue == "We should leave\nbefore it gets\ndark outside.")
        for _ in 0..<6 { _ = anonymous.readFrame("") }
        precondition(confirm("We should leave").first?.occurrenceID != firstPart[0].occurrenceID)

        var aliases = SubtitleGate(characterAliases: [.english: ["tourist": "Visitor"]])
        let english = "Tourist: Hello!"
        _ = aliases.readFrame(english, detectSpeakers: true, readNPCName: { "TOURIST L2" })
        let alias = aliases.readFrame(english, detectSpeakers: true, readNPCName: gone).subtitles.first
        precondition(alias?.speakerLabel == "Visitor" && alias?.isNPCInteraction == true)
        let plural = "Tourists: Hello there!"
        _ = aliases.readFrame(plural, detectSpeakers: true, readNPCName: { "TOURIST" })
        precondition(aliases.readFrame(plural, detectSpeakers: true, readNPCName: gone).subtitles.first?.isNPCInteraction == false)

        var unsigned = SubtitleGate()
        let plain = "Это я.\nМне пора."
        _ = unsigned.readFrame(plain, detectSpeakers: true, readNPCName: gone)
        precondition(unsigned.readFrame(plain, detectSpeakers: true, readNPCName: gone).subtitles.first?.isNPCInteraction == false)
        var disabled = SubtitleGate()
        _ = disabled.readFrame(tourist, detectSpeakers: true)
        let ordinary = disabled.readFrame(tourist, detectSpeakers: true).subtitles
        precondition(ordinary.count == 1 && ordinary[0].isNPCInteraction == nil)

        var residents = SubtitleGate()
        let residentsLine = "Местные жители: Мы с тобой знакомы?"
        _ = residents.readFrame(residentsLine, detectSpeakers: true, readNPCName: { "МЕСТНЫЕ ЖИТЕЛИ (С" })
        precondition(residents.readFrame(residentsLine, detectSpeakers: true, readNPCName: gone).subtitles.first?.isNPCInteraction == true)
    }

    static func checkRemoteDropouts() {
        for gap in [4, 5, 7, 8] {
            var gate = SubtitleGate()
            func show(_ text: String) -> [SubtitleLine] {
                gate.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
            }
            let caption = "Мэнди: Ой! Забыла про него."
            _ = show(caption)
            let first = show(caption)
            precondition(first.count == 1)
            for _ in 0..<gap { _ = show("") }
            _ = gate.readFrame("", isFresh: false, detectSpeakers: true, remotePlay: true)
            _ = show(caption)
            let again = show(caption)
            precondition(again.count == (gap < 8 ? 0 : 1))
            if let next = again.first { precondition(next.occurrenceID != first.first?.occurrenceID) }
            _ = show("Джейсон: Ой! Забыла про него.")
            precondition(show("Джейсон: Ой! Забыла про него.").count == 1)
        }

        var gate = SubtitleGate()
        func collect(_ text: String) -> [SubtitleLine] {
            (0..<4).flatMap { _ in gate.readFrame(text, confidence: 0.5, detectSpeakers: true, remotePlay: true).subtitles }
        }
        precondition(collect("Быстрее!").count == 1)
        let short = collect("Bce!")
        precondition(short.count == 1 && short[0].text == "Все!" && short[0].language == .russian)
        precondition(collect("Все!").isEmpty)
        precondition(collect("OK!").first?.language == .english)
        precondition(collect("Bce!").first?.language == .english)
    }

    static func main() {
        checkRemoteDropouts()
        do {
            var gate = SubtitleGate()
            let signed = "Мэнди: Ой! Забыла про него."
            let flash = "Ну все, ну все! Угомонись, сука."
            func read(_ text: String, confidence: Float = 1, objective: String? = nil) -> [SubtitleLine] {
                gate.readFrame(text, confidence: confidence, highlightedObjective: objective, detectSpeakers: true,
                               remotePlay: true, corroborated: true).subtitles
            }
            precondition(read(flash).isEmpty, "Unsigned dialogue needs a known language")
            precondition(read(signed).map(\.speakerLabel) == ["Мэнди"])
            precondition(read(signed).isEmpty)
            precondition(read(flash).map(\.text) == [flash])
            precondition(read("").isEmpty && read(flash).isEmpty)
            precondition(read("Погоди!").isEmpty)
            precondition(read("Джейсон: Скажи мне правду.", confidence: 0.5).isEmpty)
            precondition(read("Mandy: Wait for me!").isEmpty)
            let instruction = "Доберитесь до дома."
            precondition(read(instruction, objective: instruction).isEmpty)
            precondition(read("Мэнди: Скажи!\nДжейсон: Что?").isEmpty)
            var movie = SubtitleGate()
            precondition(movie.readFrame(signed, remotePlay: true, corroborated: true).subtitles.isEmpty)
        }
        do {
            let first = "Дебильный район! Все через одно место."
            let second = "Ты! Выкладывай деньги, быстро!"
            let both = first + "\n" + second
            var gate = SubtitleGate()
            func read(_ text: String, checked: Bool = true) -> [SubtitleLine] {
                gate.readFrame(text, detectSpeakers: true, remotePlay: true, corroborated: checked).subtitles
            }
            precondition(read(both).isEmpty, "Do not trust two new rows on their first frame")
            gate = SubtitleGate()
            precondition(read(first).isEmpty)
            let start = read(first)
            precondition(start.count == 1)
            let saved = gate
            precondition(read(both, checked: false).isEmpty)
            gate = saved
            precondition(read(first + "\nПогоди!").isEmpty)
            gate = saved
            precondition(read("Совсем другая фраза.\n" + second).isEmpty)
            gate = saved
            let added = read(both)
            precondition(added.map(\.text) == [second] && added.first?.occurrenceID == start.first?.occurrenceID)
            precondition(added.first?.fullDialogue == both)
            precondition(read(both).isEmpty && read(second).isEmpty)
        }
        do {
            let full = "Джейсон: «Последний чаптер» и копы.\nВ Амброзий так заведено."
            let clipped = "Джейсон: «Последний чалтер» и копы."
            let restored = "Джейсон: «Последний чаптер» и копы.\nВ Амброзии так заведено"
            var gate = SubtitleGate()
            func show(_ text: String) -> [SubtitleLine] {
                _ = gate.readFrame(text, detectSpeakers: true, remotePlay: true)
                return gate.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
            }
            let initial = show(full)
            precondition(initial.count == 1)
            precondition(show(clipped).isEmpty, "An OCR typo on a wrapped line's visible first row must not create an occurrence")
            precondition(show(restored).isEmpty, "The restored lower row must not replay the same caption")
            precondition(show("Бриттни: «Последний чалтер» и копы.").map(\.speakerLabel) == ["Бриттни"])
            for _ in 0..<5 { _ = gate.readFrame("") }
            let repeated = show(clipped)
            precondition(repeated.count == 1 && repeated.first?.occurrenceID != initial[0].occurrenceID)
        }
        do {
            var gate = SubtitleGate()
            let misread = "Зак Уайлдер: Сможет ли кто-нибудь из наших храбрых, могучих.\nумелых водителей"
            let clipped = "бак Уайлдер: Сможет ли кто-нибудь из наших храбрых, могучих,"
            _ = gate.readFrame(misread, detectSpeakers: true, remotePlay: true)
            let first = gate.readFrame(misread, detectSpeakers: true, remotePlay: true).subtitles
            precondition(first.map(\.speakerLabel) == ["Бак Уайлдер"] && first.first?.caption == misread)
            _ = gate.readFrame(clipped, detectSpeakers: true, remotePlay: true)
            precondition(gate.readFrame(clipped, detectSpeakers: true, remotePlay: true).subtitles.isEmpty)
            precondition(CharacterDialogue.parse(clipped, recognitionPreset: "GTA VI")?.speakerLabel == "Бак Уайлдер")
            precondition(CharacterNames.canonicalLabel("Зак Уайлдер", profile: "Other Game") == "Зак Уайлдер")
        }
        do {
            var gate = SubtitleGate()
            let guardCaption = "Охранник: Да что за черт? Все уже шло к концу!"
            let billyCaption = "билли: Так, Рики, будь здесь, держи байки наготове. Мы быстро."
            let clippedCaption = "илли: Так, Рики, будь здесь, держи байки наготове. Мы быстро."
            let frame = guardCaption + "\n" + billyCaption
            _ = gate.readFrame(frame, detectSpeakers: true, remotePlay: true)
            let lines = gate.readFrame(frame, detectSpeakers: true, remotePlay: true).subtitles
            precondition(lines.map(\.speakerLabel) == ["Охранник", "Билли"], "A lowercase game speaker must not be read as the guard's continuation")
            precondition(lines.map(\.caption) == [guardCaption, billyCaption])
            _ = gate.readFrame(clippedCaption, detectSpeakers: true, remotePlay: true)
            precondition(gate.readFrame(clippedCaption, detectSpeakers: true, remotePlay: true).subtitles.isEmpty)
            precondition(CharacterDialogue.parse("Илли: Хорошо.", recognitionPreset: "GTA VI")?.speakerLabel == "Илли")
        }
        do {
            var gate = SubtitleGate()
            let objective = "Тараньте гоночные машины."
            _ = gate.readFrame(objective, detectSpeakers: true, remotePlay: true)
            let task = gate.readFrame(objective, detectSpeakers: true, remotePlay: true).subtitles
            precondition(task.count == 1 && task[0].isObjective, "The race objective may lose its color highlight")
            let dialogue = "Местный житель: Ты обезобразил полицейский транспорт?\nМы обезобразим тебя!"
            let frame = dialogue + "\n" + objective
            _ = gate.readFrame(frame, detectSpeakers: true, remotePlay: true)
            let lines = gate.readFrame(frame, detectSpeakers: true, remotePlay: true).subtitles
            precondition(lines.map(\.caption) == [dialogue] && lines.first?.isObjective == false)
            _ = gate.readFrame(dialogue, detectSpeakers: true, remotePlay: true)
            precondition(gate.readFrame(dialogue, detectSpeakers: true, remotePlay: true).subtitles.isEmpty)
        }
        do {
            var gate = SubtitleGate()
            let name = "Член «Последнего чаптера»"
            for (caption, speech) in [(name + ": Билли...\nОй, бля. Они здесь!", "Билли...\nОй, бля. Они здесь!"),
                                      (name + ":\nКуда вы там спрятались? Выходите!", "Куда вы там спрятались? Выходите!")] {
                _ = gate.readFrame(caption, detectSpeakers: true, remotePlay: true)
                let lines = gate.readFrame(caption, detectSpeakers: true, remotePlay: true).subtitles
                precondition(lines.map(\.speakerLabel) == [name], "A quoted group name belongs to the speaker label")
                precondition(lines.map(\.text) == [speech] && lines.first?.caption == caption)
            }
        }
        do {
            var gate = SubtitleGate()
            let bad = "Последний чалтер: Мексиканцы такие. Если пролезли куда-то,\nпотом хрен выгонишь."
            let good = bad.replacingOccurrences(of: "чалтер:", with: "чаптер:")
            _ = gate.readFrame(bad, detectSpeakers: true, remotePlay: true)
            let first = gate.readFrame(bad, detectSpeakers: true, remotePlay: true).subtitles
            precondition(first.count == 1 && first.first?.caption == bad)
            _ = gate.readFrame(good, detectSpeakers: true, remotePlay: true)
            precondition(gate.readFrame(good, detectSpeakers: true, remotePlay: true).subtitles.isEmpty,
                         "An OCR variant of the known group label must not replay the visible line")
            precondition(first.first?.speakerLabel == "Последний чаптер")
        }
        do {
            let damaged = "Незнакомка: [Ло-испански] Гнида!"
            let corrected = "Незнакомка: [По-испански) Гнида!"
            for (first, second) in [(damaged, corrected), (corrected, damaged)] {
                var gate = SubtitleGate()
                func read(_ text: String) -> [SubtitleLine] {
                    _ = gate.readFrame(text, detectSpeakers: true, remotePlay: true)
                    return gate.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
                }
                let initial = read(first)
                precondition(initial.count == 1 && initial[0].caption == first)
                precondition(read(second).isEmpty, "A damaged language cue must not replay a visible line")
                precondition(initial[0].text == "Гнида!", "A damaged language cue must not be spoken")
                precondition(read("Гадюка: Гнида!").map(\.speakerLabel) == ["Гадюка"])
                for _ in 0..<5 { _ = gate.readFrame("") }
                let repeated = read(second)
                precondition(repeated.map(\.text) == ["Гнида!"] && repeated.first?.occurrenceID != initial[0].occurrenceID)
            }
            precondition(CharacterDialogue.parse("Мия: [Смеется] Сюда.")?.text == "[Смеется] Сюда.")
        }
        do {
            var gate = SubtitleGate()
            func confirm(_ text: String) -> [SubtitleLine] {
                _ = gate.readFrame(text, detectSpeakers: true, remotePlay: true)
                return gate.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
            }
            let body = "Валентина сказала, ваш общий друг оплатил машины."
            precondition(confirm("Сантино: " + body).count == 1)
            precondition(confirm("Сантино " + body).isEmpty, "A lost colon must not enqueue the same line")
            precondition(confirm("Роб: " + body).count == 1, "A different speaker may repeat the same words")
            let tail = "как будете там, обязательно спросите Роба."
            precondition(confirm("Сантино: Что тебе по карману, то ничего и не стоит, верно? Только, " + tail).count == 1)
            precondition(confirm("Только: " + tail).isEmpty, "A clipped suffix must not become a new speaker")
            precondition(confirm("Роб: " + tail).count == 1, "Keep explicitly attributed replies")
            precondition(confirm("Лусия: Я бы надела одно на тех крохотных.").count == 1)
            precondition(confirm("Лусия: Я бы надела одно на те").isEmpty, "Keep the already spoken line across a clipped prefix")
            var replacement = SubtitleGate(characterProfile: "GTA VI")
            func show(_ text: String) -> [SubtitleLine] {
                _ = replacement.readFrame(text, detectSpeakers: true, remotePlay: true)
                return replacement.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
            }
            for ending in [".", ""] {
                replacement = SubtitleGate(characterProfile: "GTA VI")
                precondition(show("Джейсон: Нам нужно уехать сегодня утром, пока не стемнело.").count == 1)
                precondition(show("Джейсон: Нам нужно уехать сегодня утром" + ending).count == 1,
                             "A complete caption must not be treated as a clipped prefix")
            }
            replacement = SubtitleGate(characterProfile: "GTA VI")
            precondition(show("Джейсон: Нам нужно уехать завтрашним рейсом.").count == 1)
            precondition(show("Джейсон: Нам нужно уехать завтра").count == 1,
                         "A complete word can also prefix a longer word in the previous caption")
            _ = gate.readFrame("", detectSpeakers: true, remotePlay: true)
            precondition(confirm("Сантино " + body).count == 1, "A new appearance must be eligible for playback")
        }
        do {
            let raw = "усия: Возьми мне «Текилу санрайз»."
            let repaired = CharacterDialogue.parse(raw, recognitionPreset: "GTA VI")
            precondition(repaired?.speakerLabel == "Лусия" && repaired?.caption == raw)
            precondition(CharacterDialogue.parse(raw, recognitionPreset: "Other Game") == nil)
            precondition(CharacterDialogue.parse("Усия: Доброе утро.", recognitionPreset: "GTA VI")?.speakerLabel == "Усия")
            precondition(CharacterNames.canonicalLabel("Тусия", profile: "GTA VI") == "Лусия")
        }
        for (left, right, distance) in [("", "", 0), ("", "а", 1), ("Лусил", "Лусия", 1),
                                         ("Джеимсон", "Джейсон!", 3), ("Кафе\u{301}", "Кафé", 1),
                                         ("prefix one two tail", "prefix 1 2 tail", 6)] {
            for limit in 0...8 {
                let expected = min(distance, limit + 1)
                precondition(SubtitleTextDistance.bounded(Array(left), Array(right), limit: limit) == expected)
                precondition(SubtitleTextDistance.bounded(Array(right), Array(left), limit: limit) == expected)
            }
        }
        do {
            let text = "Ну, пахнет лучше, чем у Буби."
            let old = "Лусил: " + text
            let new = "Лусия: " + text
            var gate = SubtitleGate()
            func read(_ text: String) -> SubtitleFrame {
                gate.readFrame(text, detectSpeakers: true, remotePlay: true)
            }
            _ = read(old)
            let first = read(old).subtitles.first?.occurrenceID
            _ = read("")
            _ = read(new)
            let afterGap = read(new)
            precondition(first != nil && afterGap.subtitles.count == 1 && afterGap.subtitles[0].occurrenceID != first)
            precondition(afterGap.speakerCorrections.isEmpty)
            _ = read(new + "\n" + old)
            let twoSpeakers = read(new + "\n" + old)
            precondition(twoSpeakers.subtitles.first?.detectedSpeakerLabel == "Лусил" && twoSpeakers.speakerCorrections.isEmpty)
        }
        do {
            // Clip four, slots 167–175. Both Vision passes misread the
            // last name while the same dialogue remained on screen.
            let body = "Но мне... мне надо..."
            var gate = SubtitleGate()
            func read(_ name: String, _ words: String = "Но мне... мне надо...") -> SubtitleFrame {
                gate.readFrame(name + ": " + words, detectSpeakers: true, remotePlay: true, corroborated: true)
            }
            let first = read("Кэл").subtitles.first?.occurrenceID
            precondition(first != nil)
            for _ in 1..<8 { precondition(read("Кэл").subtitles.isEmpty) }
            let last = read("Кол")
            precondition(last.subtitles.isEmpty && last.speakerCorrections.isEmpty, "A label misread repeated Cal's line")
            precondition(read("Кэл").subtitles.isEmpty)
            precondition(read("Брайан").subtitles.first?.text == body)
            gate = SubtitleGate()
            let typo = read("Кол").subtitles.first?.occurrenceID
            let corrected = read("Кэл")
            precondition(typo != nil && corrected.subtitles.isEmpty && corrected.speakerCorrections.count == 1)
            precondition(corrected.speakerCorrections.first?.occurrenceID == typo)
            precondition(read("Кол", "Мне пора.").subtitles.count == 1)
            gate = SubtitleGate(characterProfile: "Custom")
            precondition(read("Кэл").subtitles.count == 1 && read("Кол").subtitles.count == 1)
            gate = SubtitleGate()
            _ = read("Кэл")
            _ = gate.readFrame("", detectSpeakers: true, remotePlay: true)
            precondition(read("Кол").subtitles.count == 1)
        }
        do {
            // Vision alternates between both names while «Мэнди: Знаю, ч-что врешь...» stays on screen.
            var gate = SubtitleGate()
            func read(_ name: String) -> SubtitleFrame {
                gate.readFrame(name + ": Знаю, ч-что врешь...", detectSpeakers: true, remotePlay: true, corroborated: true)
            }
            precondition(read("Мэнди").subtitles.count == 1)
            for name in ["Манди", "Манди", "Мэнди", "Манди"] {
                let next = read(name)
                precondition(next.subtitles.isEmpty && next.speakerCorrections.isEmpty, "A label misread repeated Mandy's line")
            }
            gate = SubtitleGate()
            precondition(read("Манди").subtitles.count == 1)
            precondition(read("Мэнди").speakerCorrections.first?.speakerLabel == "Мэнди")
        }
        do {
            // Thirty letters a second add two between reads. The line is spoken once, when it is complete.
            let line = "Мы с тобой должны были пожениться"
            var gate = SubtitleGate(), now = 1.0, spoken: [String] = []
            for count in stride(from: 5, through: line.count + 8, by: 2) {
                now += 0.06
                spoken += gate.readFrame(String(line.prefix(count)), detectSpeakers: true, remotePlay: true, observedAt: now)
                    .subtitles.map(\.text)
            }
            precondition(spoken == [line], "Typed text was read in parts: \(spoken)")
        }
        do {
            // Reads of a changing picture can follow every 60 ms. Eight misses then last half a second.
            var gate = SubtitleGate(), now = 10.0
            func read(_ text: String, after gap: Double) -> [SubtitleLine] {
                now += gap
                return gate.readFrame(text, detectSpeakers: true, remotePlay: true, corroborated: !text.isEmpty, observedAt: now).subtitles
            }
            let line = "Джейсон: Ладно, вроде бы все."
            precondition(read(line, after: 0).count == 1)
            for _ in 0..<9 { precondition(read("", after: 0.06).isEmpty) }
            precondition(read(line, after: 0.06).isEmpty, "Frequent reads repeated a visible line")
            for _ in 0..<9 { precondition(read("", after: 0.125).isEmpty) }
            precondition(read(line, after: 0.125).count == 1, "The same words after a second are a new line")
        }
        do {
            let tail = "и ты - ответ на мои молитвы."
            let full = "Незнакомый человек: Я усердно молился,\n" + tail
            var gate = SubtitleGate()
            func read(_ text: String) -> [SubtitleLine] {
                gate.readFrame(text, detectSpeakers: true, remotePlay: true).subtitles
            }
            precondition(read(tail).isEmpty && read(full).isEmpty)
            let recovered = read(tail)
            precondition(recovered.map(\.text) == ["Я усердно молился,\n" + tail])
            precondition(recovered.first?.speakerLabel == "Незнакомый человек")
            precondition(read(full).isEmpty && read(full).isEmpty)
            gate = SubtitleGate()
            precondition(read(tail).isEmpty && read(full).isEmpty)
            gate.discardPendingObservations()
            precondition(read(tail).isEmpty)
            gate = SubtitleGate()
            precondition(read(tail).isEmpty && read(full).isEmpty && read("Аня: " + tail).isEmpty)
            gate = SubtitleGate()
            let first = "Лусия: Давай, что ли, я возьмусь за ноги, а ты"
            let both = first + "...\nДа, да, да"
            precondition(read(both).isEmpty && read(both).count == 1)
            for frame in [first + "...", first + "с", both, both] { precondition(read(frame).isEmpty) }
        }

        checkNPCInteractions()
        var gate = SubtitleGate()
        precondition(gate.accept("Нам пора") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == "Нам пора уходить.")
        precondition(gate.accept("Нам пора уходить!") == nil)
        precondition(gate.accept("Нам пора уходить!") == nil)
        precondition(gate.accept("") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        for _ in 0..<5 { precondition(gate.accept("") == nil) }
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == "Нам пора уходить.")

        var spelling = SubtitleGate()
        precondition(spelling.accept("Черт!") == nil)
        precondition(spelling.accept("Черт!") == "Черт!")
        precondition(spelling.accept("Чёрт!") == nil)
        precondition(spelling.accept("Чёрт!") == nil)
        precondition(spelling.accept("Черт!") == nil)
        precondition(spelling.accept("Черт!") == nil)

        var interrupted = SubtitleGate()
        let twoLines = "Ключи в бардачке.\nВозьми их, пока я за рулём."
        precondition(interrupted.accept(twoLines) == nil)
        precondition(interrupted.accept(twoLines) == twoLines)
        for fragment in ["Возьми их, пока я за рулем.", "Ключи в бардачке.", twoLines] {
            precondition(interrupted.accept(fragment) == nil)
            precondition(interrupted.accept(fragment) == nil)
        }
        precondition(interrupted.accept("Куда едем?") == nil)
        precondition(interrupted.accept("Куда едем?") == "Куда едем?")
        precondition(interrupted.accept(twoLines) == nil)
        precondition(interrupted.accept(twoLines) == twoLines)

        var stalled = SubtitleGate()
        precondition(stalled.accept("Подожди.") == nil)
        for _ in 0..<6 { precondition(stalled.accept("Подожди.", isFresh: false) == nil) }
        precondition(stalled.accept("Подожди.") == "Подожди.")
        precondition(stalled.accept("") == nil)
        for _ in 0..<6 { precondition(stalled.accept("", isFresh: false) == nil) }
        precondition(stalled.accept("Подожди.") == nil)
        precondition(stalled.accept("Подожди.") == nil)
        for _ in 0..<5 { precondition(stalled.accept("") == nil) }
        precondition(stalled.accept("Подожди.") == nil)
        precondition(stalled.accept("Подожди.") == "Подожди.")

        var gameplay = SubtitleGate()
        let objective = "Найдите машину."
        precondition(gameplay.accept(objective) == nil)
        precondition(gameplay.accept(objective) == objective)

        var map = SubtitleGate()
        let charles = "Доберитось до квартиры Чарльза."
        precondition(map.accept(charles, confidence: 0.5, highlightedObjective: charles) == nil)
        precondition(map.accept(charles, confidence: 0.5, highlightedObjective: charles) == charles)
        for _ in 0..<30 { precondition(map.accept("") == nil) }
        let corrected = "Доберитесь до квартиры Чарльза."
        let overMap = "Открою карту.\n\(corrected)"
        precondition(map.accept(overMap) == nil)
        precondition(map.accept(overMap) == "Открою карту.")
        for _ in 0..<30 { precondition(map.accept("") == nil) }
        precondition(map.accept(corrected) == nil)
        precondition(map.accept(corrected) == nil)
        let clipped = "Доберитесь до квартиры"
        precondition(map.accept(clipped) == nil)
        precondition(map.accept(clipped) == nil)
        let nextObjective = "Доберитесь до квартиры Луисии."
        precondition(map.accept(nextObjective, highlightedObjective: nextObjective) == nil)
        precondition(map.accept(nextObjective, highlightedObjective: nextObjective) == nextObjective)
        precondition(map.accept(charles, highlightedObjective: charles) == nil)
        precondition(map.accept(charles, highlightedObjective: charles) == charles)

        var addresses = SubtitleGate()
        let firstAddress = "Доберитесь до квартиры 12."
        let secondAddress = "Доберитесь до квартиры 13."
        precondition(addresses.accept(firstAddress, highlightedObjective: firstAddress) == nil)
        precondition(addresses.accept(firstAddress, highlightedObjective: firstAddress) == firstAddress)
        precondition(addresses.accept(secondAddress, highlightedObjective: secondAddress) == nil)
        precondition(addresses.accept(secondAddress, highlightedObjective: secondAddress) == secondAddress)
        for dialogue in ["Налево!", "Тут дорога перекрыта.", "Я вижу другой выезд."] {
            let screen = "\(dialogue)\n\(objective)"
            precondition(gameplay.accept(screen) == nil)
            precondition(gameplay.accept(screen) == dialogue, "The visible objective should only be read once")
            precondition(gameplay.accept(dialogue) == nil)
        }
        for _ in 0..<5 { precondition(gameplay.accept("") == nil) }
        precondition(gameplay.accept(objective) == nil)
        precondition(gameplay.accept(objective) == objective)

        var separateRows = SubtitleGate()
        precondition(separateRows.accept("Садись.\nНайдите машину.") == nil)
        precondition(separateRows.accept("Поехали.\nНайдите машину.") == objective,
                     "A row can stabilize even when the other row changes")
        precondition(separateRows.accept("Поехали.\nНайдите машину.") == "Поехали.")

        var ocrJitter = SubtitleGate()
        let full = "Йо, Джей, ты говорил, у вас реальные проблемы. Все окей?"
        precondition(ocrJitter.accept(full) == nil)
        precondition(ocrJitter.accept(full) == full)
        for variant in ["Ио. Джей, ты говорил, у вас реальные проблемы. Все окей?",
                        "Йо, Джей, ты говорил, у вас реальные проблемы. Все",
                        full] {
            precondition(ocrJitter.accept(variant) == nil)
            precondition(ocrJitter.accept(variant) == nil, "An OCR variation should not replay a visible line")
        }
        for _ in 0..<5 { precondition(ocrJitter.accept("") == nil) }
        precondition(ocrJitter.accept(full) == nil)
        precondition(ocrJitter.accept(full) == full)

        var compressed = SubtitleGate()
        let firstRead = "А, Ванессы. От Буби чаще свагивают без предупреждения"
        let clearerRead = "А, Ванессы. От Буби чаще сваливают без предупреждения"
        precondition(compressed.accept(firstRead) == nil)
        precondition(compressed.accept(clearerRead) == clearerRead,
                     "Two consistent readings may differ on a compressed frame")
        let upper = "В Кросстаун. Общественный центр"
        let lower = "на Северо-Западной 4-й авекю."
        let destination = "\(upper)\n\(lower)"
        precondition(compressed.accept(destination) == nil)
        precondition(compressed.accept(destination) == destination)
        for screen in ["\(upper)\nна Северо западнои 4 и авеню:",
                       "ạ\(upper)\nма Северо-Западной 4-й авеню",
                       "\(upper)\nМа Северо-Западной 4-й авеню",
                       destination] {
            precondition(compressed.accept(screen) == nil, "The same destination must not be read again")
        }

        var drifting = SubtitleGate()
        let changingReads = [
            "А а. Ванес си Ст Буби чаще сваливают без предупреждения",
            "Ванес с. Ст буби чаще свалива от без предупреждения",
            "А а. Ванес си. Ст Вуби чаще сваливают без предупреждения",
            "А а. Ванес с От Буби чаще свагива от без предупреждения",
            "я а. Ванес ста Ст Буби чаще свалива от без предупреждения",
            "А а. Ваней си Вт Буби наще сваливают без предупреждения",
            "А а. Ванессы Ст Буби маще свагиез от без предупреждения",
            "я а. Ванессы От Буби ваще сваливают без предупреждения",
            "А а. Ванессы. От буби чаще свагивают без предупреждения",
            "А а. Ванесс. От буби маще сваливают бе з предупреждения",
            "06. Ванессы От буби фаще сваливают без предупреждения",
            "В 1 Ванессы от Буби каще Свагиезют без предупреждения",
            "Аа Ванес-ы Ст Буби наще сваливают без предупреждения",
            "•Ванессы Ст Буби чаще свалива от без предупреждения"
        ]
        precondition(changingReads.compactMap { drifting.accept($0) }.count == 1,
                     "Small OCR changes must not replay a line as they accumulate")

        var fragments = SubtitleGate()
        let shortReads = ["О-о-о а Есть что?", "О-о-о. Есть что?", "Есть что?", "О-о-о. Есть что?",
                          "Есть что?", "Есть что?", "О-в-о. Есть что?", "О-в-о.. Есть что?"]
        precondition(shortReads.compactMap { fragments.accept($0) }.count == 1)

        var overlap = SubtitleGate()
        let firstPair = "Эй Эйней эй. Какого хера?\nБро, уймись, ладно?"
        precondition(overlap.accept(firstPair) == nil)
        precondition(overlap.accept(firstPair) == firstPair)
        let brokenPair = "Бро, уимись, паано?\nЭй! Эй, какого хера?!"
        _ = overlap.accept(brokenPair)
        _ = overlap.accept(brokenPair)
        let recoveredPair = "Бро, уймись, ладно?\nЭй! Эй, какого хера?!"
        precondition(overlap.accept(recoveredPair) == nil)
        precondition(overlap.accept(recoveredPair) == nil)

        var remote = SubtitleGate()
        let weak = "Постой минуту."
        precondition(remote.readFrame(weak, confidence: 0.45, remotePlay: true).subtitles.isEmpty)
        precondition(remote.readFrame(weak, confidence: 0.45, remotePlay: true).subtitles.isEmpty)
        precondition(remote.readFrame(weak, confidence: 1, isFresh: false, remotePlay: true).subtitles.isEmpty)
        precondition(remote.readFrame(weak, confidence: 0.48, remotePlay: true).subtitles.first?.text == weak)
        var suspendedConfirmation = SubtitleGate()
        for _ in 0..<2 { precondition(suspendedConfirmation.readFrame(weak, confidence: 0.4, remotePlay: true).subtitles.isEmpty) }
        suspendedConfirmation.discardPendingObservations()
        for _ in 0..<2 { precondition(suspendedConfirmation.readFrame(weak, confidence: 0.4, remotePlay: true).subtitles.isEmpty) }
        precondition(suspendedConfirmation.readFrame(weak, confidence: 0.4, remotePlay: true).subtitles.first?.text == weak)
        suspendedConfirmation.discardPendingObservations()
        for _ in 0..<3 { precondition(suspendedConfirmation.readFrame(weak, confidence: 0.4, remotePlay: true).subtitles.isEmpty) }
        for readings: [Float] in [[0.45, 0.5], [0.8, 0.4]] {
            var mixed = SubtitleGate()
            precondition(mixed.readFrame(weak, confidence: readings[0], remotePlay: true).subtitles.isEmpty)
            precondition(mixed.readFrame(weak, confidence: readings[1], remotePlay: true).subtitles.first?.text == weak)
        }
        let english = "Wait a minute."
        for _ in 0..<3 { precondition(remote.readFrame(english, confidence: 0.4, remotePlay: true).subtitles.isEmpty) }
        precondition(remote.readFrame(english, confidence: 0.4, remotePlay: true).subtitles.first?.text == english)

        var uncertain = SubtitleGate()
        let uncertainReads = ["Че. ланке в рука не дать?", "Че. ланке в рухи не дать?",
                              "Че, даже в руки не депль?", "Че, лаке в руки не даль?", "Че, лаже в руки не даль?"]
        precondition(uncertainReads.compactMap { uncertain.accept($0, confidence: 0.5) }.count == 1)

        var rankedReads = SubtitleGate()
        precondition(rankedReads.accept(clearerRead, confidence: 1) == nil)
        precondition(rankedReads.accept(firstRead, confidence: 0.5) == clearerRead)

        var languages = SubtitleGate()
        precondition(languages.accept("Побыстрее!") == nil)
        precondition(languages.accept("Побыстрее!") == "Побыстрее!")
        precondition(languages.accept("PAUSAND") == nil)
        precondition(languages.accept("PAUSAND") == nil, "A language switch needs more evidence")
        precondition(languages.accept("") == nil)
        for _ in 0..<3 { precondition(languages.accept("Taaม", confidence: 0.3) == nil) }
        precondition(languages.accept("") == nil)
        for _ in 0..<2 { precondition(languages.accept("Where are you going?") == nil) }
        precondition(languages.accept("Where are you going?") == "Where are you going?")
        print("Subtitle stability, OCR duplicates, true repeats, and replay passed.")
    }
}
