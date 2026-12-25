import CoreGraphics

@main
struct SubtitleTextSelectorTests {
    static func main() {
        let wide = CGSize(width: 1920, height: 650)
        let red = observation("КРАСН", x: 0.24, y: 0.13, white: 0.2)
        let bumper = observation("R1", x: 0.36, y: 0.13, white: 0.2)
        let title = observation("Джоуи: Он будет выглядеть так,", x: 0.5, y: 0.22, white: 0.2)
        let wrap = observation("будто только с конвейера сошел...", x: 0.5, y: 0.13, white: 0.2)
        for menu in [[bumper], [red, bumper], [observation("BLUE R1", x: 0.4, y: 0.13, white: 0.2)]] {
            precondition(SubtitleTextSelector.recognize(from: menu, frameSize: wide, detectSpeakers: true) == nil)
            precondition(SubtitleTextSelector.recognize(from: menu, frameSize: wide) != nil)
            precondition(SubtitleTextSelector.recognize(from: menu + [title, wrap], frameSize: wide,
                rowSeparator: "\n", detectSpeakers: true)?.line.text == title.text + "\n" + wrap.text)
        }
        for text in ["Мия: Нажми R1!", "Jason: R1", "Press R1", "TURN RIGHT!"] {
            let spoken = observation(text, x: 0.5, y: 0.13, white: 0.2)
            precondition(SubtitleTextSelector.recognize(from: [spoken], frameSize: wide, detectSpeakers: true)?.line.text == text)
        }
        // Measured boxes of a wrapped caption. The height of its last word varied from 0.36 to 0.92 of the first row.
        for (upper, lower) in [(CGRect(x: 0.2123, y: 0.351, width: 0.5879, height: 0.283), CGRect(x: 0.4772, y: 0.133, width: 0.0436, height: 0.105)),
                               (CGRect(x: 0.2081, y: 0.352, width: 0.5837, height: 0.282), CGRect(x: 0.4772, y: 0.117, width: 0.0436, height: 0.167))] {
            let first = SubtitleTextSelector.Observation(text: "Lucia: An old friend of my brother's. You had better not", bounds: upper, inkFraction: 0.2)
            let last = SubtitleTextSelector.Observation(text: "ask.", bounds: lower, inkFraction: 0.2)
            let crop = CGSize(width: 1010, height: 120)
            precondition(SubtitleTextSelector.recognize(from: [first, last], frameSize: crop, rowSeparator: "\n", detectSpeakers: true)?.line.text
                == first.text + "\nask.", "The last word lost its caption")
            let mark = SubtitleTextSelector.Observation(text: "ESEN", bounds: lower, inkFraction: 0.2)
            precondition(SubtitleTextSelector.recognize(from: [first, mark], frameSize: crop, rowSeparator: "\n", detectSpeakers: true)?.line.text
                .contains(first.text + "\n") != true, "Scenery below a caption became a part of it")
        }
        let menuObjective = SubtitleTextSelector.Observation(text: "BLUE R1", bounds: bumper.bounds, inkFraction: 0.2,
                                                        hasObjectiveHighlight: true)
        precondition(SubtitleTextSelector.recognize(from: [menuObjective], frameSize: wide,
                                                   detectSpeakers: true)?.highlightedObjective == menuObjective.text)
        let promptDialogue = observation("Andrea: Come on!", x: 0.50, y: 0.13, white: 0.2)
        for prompt in ["L1 OPEN INVENTORY", "• OPEN INVENTORY", "LJ OPEN INVENTORY"] {
            let hud = observation(prompt, x: 0.5, y: 0.22, white: 0.2)
            precondition(SubtitleTextSelector.recognize(from: [hud, promptDialogue], frameSize: wide,
                detectSpeakers: true)?.line.text == promptDialogue.text)
            precondition(SubtitleTextSelector.recognize(from: [hud], frameSize: wide)?.line.text == prompt)
        }

        for (caption, prompt) in [("Мия: Вот сюда, ага. Хоть отдышитесь сейчас.", "L1 ПИСТОЛЕТ GIRARDIES9"),
                                  ("Лусия: Блин.", "• ШТУРМОВАЯ ВИНТОВКА DUKE 556"),
                                  ("Mia: Come over here.", "L1 PISTOL GIRARDIES9")] {
            let dialogue = observation(caption, x: 0.5, y: 0.22, white: 0.2)
            let hud = observation(prompt, x: 0.5, y: 0.13, white: 0.2)
            precondition(SubtitleTextSelector.recognize(from: [dialogue, hud], frameSize: wide,
                rowSeparator: "\n", detectSpeakers: true)?.line.text == caption,
                "A weapon prompt below dialogue must not become part of the subtitle")
            precondition(SubtitleTextSelector.recognize(from: [hud], frameSize: wide, detectSpeakers: true) == nil)
            precondition(SubtitleTextSelector.recognize(from: [hud], frameSize: wide)?.line.text == prompt)
        }
        let button = observation("L1", x: 0.445, y: 0.13, white: 0.2)
        let weapon = observation("ПИСТОЛЕТ GIRARDIES9", x: 0.555, y: 0.13, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [button, weapon], frameSize: wide, detectSpeakers: true) == nil,
                     "Vision may split a weapon prompt into two observations")
        let weaponDialogue = observation("Мия: ПИСТОЛЕТ GIRARDIES9!", x: 0.5, y: 0.13, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [weaponDialogue], frameSize: wide,
            detectSpeakers: true)?.line.text == weaponDialogue.text)

        let signs = [
            observation("ОТКРЫТО", x: 0.13, y: 0.23, white: 0.24),
            observation("ВЫХОД", x: 0.50, y: 0.79, white: 0.28),
            observation("КАФЕ", x: 0.50, y: 0.42, white: 0.02)
        ]
        let plate = observation("КВ-4827", x: 0.50, y: 0.07, white: 0.21)
        let foreignPlate = observation("А 123 ВС 799", x: 0.50, y: 0.07, white: 0.21)
        let top = observation("Ключи в бардачке.", x: 0.50, y: 0.22, white: 0.21)
        let bottom = observation("Возьми их, пока я за рулём.", x: 0.50, y: 0.13, white: 0.19)
        precondition(SubtitleTextSelector.recognize(from: signs + [plate, foreignPlate], frameSize: wide) == nil)
        precondition(SubtitleTextSelector.recognize(from: [bottom, plate, top] + signs, frameSize: wide)?.line.text
            == "Ключи в бардачке. Возьми их, пока я за рулём.")
        precondition(SubtitleTextSelector.recognize(from: [bottom, plate, top] + signs, frameSize: wide,
                                                rowSeparator: "\n")?.line.text
            == "Ключи в бардачке.\nВозьми их, пока я за рулём.")
        let englishTop = observation("The keys are in the glove box.", x: 0.50, y: 0.22, white: 0.21)
        let englishBottom = observation("Grab them while I drive.", x: 0.50, y: 0.13, white: 0.19)
        let englishPlate = observation("ABC-1234", x: 0.50, y: 0.07, white: 0.21)
        precondition(SubtitleTextSelector.recognize(from: [bottom, top, englishPlate], frameSize: wide)?.line.language == .russian)
        precondition(SubtitleTextSelector.recognize(from: [englishBottom, englishPlate, englishTop], frameSize: wide)?.line.language == .english)
        precondition(SubtitleTextSelector.recognize(from: [englishBottom, englishPlate, englishTop], frameSize: wide,
                                                rowSeparator: "\n")?.line.text
            == "The keys are in the glove box.\nGrab them while I drive.")
        precondition(SubtitleTextSelector.recognize(from: [plate, bottom], frameSize: wide)?.line.text
            == "Возьми их, пока я за рулём.")
        let numbered = observation("Жди у дома 4827.", x: 0.50, y: 0.12, white: 0.23)
        precondition(SubtitleTextSelector.recognize(from: [numbered], frameSize: wide)?.line.text == "Жди у дома 4827.")
        // Unsigned OCR recorded during a GTA VI chase. The car stayed in the subtitle column.
        let reply = observation("Водители: Иди к черту!", x: 0.50, y: 0.18, white: 0.21)
        for text in ["99V", "CW6 75D", "CW6 $ 75D", "CW6% 75D", "CW65. 75D", "CW6.5. 75D", "CW6 55 75D", "CW6 5 75D", "6FQ899V"] {
            let fragment = observation(text, x: 0.50, y: 0.09, white: 0.21)
            precondition(SubtitleTextSelector.recognize(from: [fragment], frameSize: wide, detectSpeakers: true) == nil,
                         "Game OCR accepted a car plate: " + text)
            precondition(SubtitleTextSelector.recognize(from: [reply, fragment], frameSize: wide, detectSpeakers: true)?.line.text == reply.text)
        }
        for text in ["Jason: 99V", "Meet at 99V.", "10-4, copy.", "Джейсон: Дом 99.", "OK!", "MP3", "F16", "Take the A320."] {
            let spoken = observation(text, x: 0.50, y: 0.18, white: 0.21)
            precondition(SubtitleTextSelector.recognize(from: [spoken], frameSize: wide, detectSpeakers: true)?.line.text == text, "Lost dialogue: " + text)
        }
        let movieCode = observation("99V", x: 0.50, y: 0.18, white: 0.21)
        precondition(SubtitleTextSelector.recognize(from: [movieCode], frameSize: wide)?.line.text == movieCode.text)
        let tight = CGSize(width: 720, height: 140)
        let tightTop = observation("Пошли.", x: 0.53, y: 0.77, height: 0.24, white: 0.2)
        let tightBottom = observation("Я за тобой.", x: 0.53, y: 0.43, height: 0.22, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [tightBottom, tightTop], frameSize: tight)?.line.text
            == "Пошли. Я за тобой.")
        let game = CGSize(width: 2480, height: 380)
        let objective = observation("Доберитесь до квартиры.", x: 0.501, y: 0.158, height: 0.144, white: 0.2)
        let dialogue = observation("Погнали отсюда", x: 0.498, y: 0.459, height: 0.124, white: 0.2)
        let shirt = observation("OF HEARTS", x: 0.688, y: 0.554, height: 0.702, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [shirt], frameSize: game) == nil,
                     "Large off-center lettering should not be treated as a subtitle")
        precondition(SubtitleTextSelector.recognize(from: [objective, dialogue], frameSize: game,
                                                 rowSeparator: "\n")?.line.text == "Погнали отсюда\nДоберитесь до квартиры.")
        // Remote Play frame: the upper named row has only 4.2% white ink.
        let jason = SubtitleTextSelector.Observation(text: "Джейсон: Испугался.",
            bounds: CGRect(x: 0.272, y: 0.504, width: 0.460, height: 0.281), inkFraction: 0.042, confidence: 0.5)
        let locals = SubtitleTextSelector.Observation(text: "Местные жители: Привет. Чего надо?",
            bounds: CGRect(x: 0.100, y: 0.097, width: 0.812, height: 0.272), inkFraction: 0.089)
        let pair = SubtitleTextSelector.recognize(from: [jason, locals], frameSize: CGSize(width: 1020, height: 205),
                                                  rowSeparator: "\n", detectSpeakers: true)
        precondition(pair?.line.text == jason.text + "\n" + locals.text)
        let remotePlay = CGSize(width: 1600, height: 384)
        let faintDialogue = SubtitleTextSelector.Observation(text: "А, Ванессы. От Буби чаще сваливают без предупреждения",
            bounds: CGRect(x: 0.018, y: 0.206, width: 0.829, height: 0.13), inkFraction: 0.037)
        let verticalLogo = SubtitleTextSelector.Observation(text: "PAUSAND",
            bounds: CGRect(x: 0.247, y: 0.545, width: 0.044, height: 0.465), inkFraction: 0.121, confidence: 0.3)
        let weakGibberish = SubtitleTextSelector.Observation(text: "LEIRIT TAH",
            bounds: CGRect(x: 0.384, y: 0.2, width: 0.191, height: 0.11), inkFraction: 0.012, confidence: 0.3)
        precondition(SubtitleTextSelector.recognize(from: [verticalLogo, weakGibberish], frameSize: remotePlay) == nil)
        precondition(SubtitleTextSelector.recognize(from: [faintDialogue, verticalLogo], frameSize: remotePlay)?.line.text
            == faintDialogue.text)
        let outline = SubtitleTextSelector.Observation(text: "Да побыстрее!",
            bounds: CGRect(x: 0.332, y: 0.177, width: 0.205, height: 0.149), inkFraction: 0.006)
        precondition(SubtitleTextSelector.recognize(from: [verticalLogo, outline], frameSize: remotePlay)?.line.text
            == outline.text)
        let grayOnDark = inkFraction(strokes: [126, 128, 130, 255], background: [22, 20, 18, 255])
        let grayOnMidtone = inkFraction(strokes: [126, 128, 130, 255], background: [88, 84, 83, 255])
        let coloredOnDark = inkFraction(strokes: [76, 129, 180, 255], background: [22, 20, 18, 255])
        let oneWord = observation("Черт!", x: 0.50, y: 0.52, white: grayOnDark)
        let graySign = observation("ВЫХОД", x: 0.13, y: 0.52, white: grayOnDark)
        precondition(SubtitleTextSelector.recognize(from: [oneWord, plate, graySign], frameSize: wide)?.line.text == "Черт!")
        let dimBottom = observation("Я за тобой.", x: 0.50, y: 0.43, height: 0.22, white: grayOnDark)
        precondition(SubtitleTextSelector.recognize(from: [tightTop, dimBottom], frameSize: tight, rowSeparator: "\n")?.line.text
            == "Пошли.\nЯ за тобой.")
        for nonSubtitle in [grayOnMidtone, coloredOnDark] {
            let dullSign = observation("КАФЕ", x: 0.50, y: 0.42, white: nonSubtitle)
            precondition(SubtitleTextSelector.recognize(from: [dullSign, plate], frameSize: wide) == nil)
        }
        precondition(SubtitleLine(text: "GPS не работает.")?.language == .russian)
        precondition(SubtitleLine(text: "Да. Take the next right.")?.language == .english)
        precondition(SubtitleLine(text: "4827!") == nil)
        checkObjectiveHighlight()
        print("Centered two-line subtitles survive, while signs and license plates are ignored.")
    }

    private static func checkObjectiveHighlight() {
        let width = 120
        let height = 60
        let bounds = CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.2)
        for hasPinkBackground in [false, true] {
            let pixels = (0..<(width * height)).flatMap { index -> [UInt8] in
                let x = index % width
                let y = index / width
                if (50..<64).contains(x), hasPinkBackground || (38..<45).contains(y) {
                    return [150, 70, 200, 255]
                }
                return x.isMultiple(of: 6) && (36..<48).contains(y) ? [220, 220, 220, 255] : [20, 20, 20, 255]
            }
            let appearance = pixels.withUnsafeBufferPointer {
                SubtitleTextSelector.textAppearance(in: bounds, bytes: $0.baseAddress!, width: width,
                                                     height: height, stride: width * 4)
            }
            let objective = SubtitleTextSelector.Observation(text: "Доберитесь до квартиры Чарльза.", bounds: bounds,
                inkFraction: appearance.inkFraction, hasObjectiveHighlight: appearance.hasObjectiveHighlight)
            let recognition = SubtitleTextSelector.recognize(from: [objective], frameSize: CGSize(width: width, height: height))
            precondition(recognition?.line.text == objective.text)
            precondition(recognition?.highlightedObjective == (hasPinkBackground ? nil : objective.text))
        }
    }

    private static func inkFraction(strokes: [UInt8], background: [UInt8]) -> Double {
        let width = 40
        let height = 24
        let pixels = (0..<(width * height)).flatMap { $0.isMultiple(of: 8) ? strokes : background }
        return pixels.withUnsafeBufferPointer {
            SubtitleTextSelector.textAppearance(in: CGRect(x: 0, y: 0, width: 1, height: 1),
                                                bytes: $0.baseAddress!, width: width, height: height,
                                                stride: width * 4).inkFraction
        }
    }

    private static func observation(_ text: String, x: Double, y: Double, height: Double = 0.075,
                                    white: Double) -> SubtitleTextSelector.Observation {
        SubtitleTextSelector.Observation(text: text,
            bounds: CGRect(x: x - 0.055, y: y - height / 2, width: 0.11, height: height),
            inkFraction: white)
    }
}
