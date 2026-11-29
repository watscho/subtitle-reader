import CoreGraphics

@main
struct SubtitleTextSelectorTests {
    static func main() {
        let wide = CGSize(width: 1920, height: 650)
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
        let tight = CGSize(width: 720, height: 140)
        let tightTop = observation("Пошли.", x: 0.53, y: 0.77, height: 0.24, white: 0.2)
        let tightBottom = observation("Я за тобой.", x: 0.53, y: 0.43, height: 0.22, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [tightBottom, tightTop], frameSize: tight)?.line.text
            == "Пошли. Я за тобой.")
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
        print("Centered two-line subtitles survive, while signs and license plates are ignored.")
    }

    private static func inkFraction(strokes: [UInt8], background: [UInt8]) -> Double {
        let width = 40
        let height = 24
        let pixels = (0..<(width * height)).flatMap { $0.isMultiple(of: 8) ? strokes : background }
        return pixels.withUnsafeBufferPointer {
            SubtitleTextSelector.textInkFraction(in: CGRect(x: 0, y: 0, width: 1, height: 1),
                                                 bytes: $0.baseAddress!, width: width, height: height, stride: width * 4)
        }
    }

    private static func observation(_ text: String, x: Double, y: Double, height: Double = 0.075,
                                    white: Double) -> SubtitleTextSelector.Observation {
        SubtitleTextSelector.Observation(text: text,
            bounds: CGRect(x: x - 0.055, y: y - height / 2, width: 0.11, height: height),
            inkFraction: white)
    }
}
