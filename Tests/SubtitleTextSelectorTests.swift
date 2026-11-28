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
        precondition(SubtitleTextSelector.recognize(from: [bottom, plate, top] + signs, frameSize: wide)?.text
            == "Ключи в бардачке. Возьми их, пока я за рулём.")
        precondition(SubtitleTextSelector.recognize(from: [bottom, plate, top] + signs, frameSize: wide,
                                                rowSeparator: "\n")?.text
            == "Ключи в бардачке.\nВозьми их, пока я за рулём.")
        let englishTop = observation("The keys are in the glove box.", x: 0.50, y: 0.22, white: 0.21)
        let englishBottom = observation("Grab them while I drive.", x: 0.50, y: 0.13, white: 0.19)
        let englishPlate = observation("ABC-1234", x: 0.50, y: 0.07, white: 0.21)
        precondition(SubtitleTextSelector.recognize(from: [bottom, top, englishPlate], frameSize: wide)?.language == .russian)
        precondition(SubtitleTextSelector.recognize(from: [englishBottom, englishPlate, englishTop], frameSize: wide)?.language == .english)
        precondition(SubtitleTextSelector.recognize(from: [englishBottom, englishPlate, englishTop], frameSize: wide,
                                                rowSeparator: "\n")?.text
            == "The keys are in the glove box.\nGrab them while I drive.")
        precondition(SubtitleTextSelector.recognize(from: [plate, bottom], frameSize: wide)?.text
            == "Возьми их, пока я за рулём.")
        let numbered = observation("Жди у дома 4827.", x: 0.50, y: 0.12, white: 0.23)
        precondition(SubtitleTextSelector.recognize(from: [numbered], frameSize: wide)?.text == "Жди у дома 4827.")
        let tight = CGSize(width: 720, height: 140)
        let tightTop = observation("Пошли.", x: 0.53, y: 0.77, height: 0.24, white: 0.2)
        let tightBottom = observation("Я за тобой.", x: 0.53, y: 0.43, height: 0.22, white: 0.2)
        precondition(SubtitleTextSelector.recognize(from: [tightBottom, tightTop], frameSize: tight)?.text
            == "Пошли. Я за тобой.")
        precondition(SubtitleLine(text: "GPS не работает.")?.language == .russian)
        precondition(SubtitleLine(text: "Да. Take the next right.")?.language == .english)
        precondition(SubtitleLine(text: "4827!") == nil)
        print("Centered two-line subtitles survive, while signs and license plates are ignored.")
    }

    private static func observation(_ text: String, x: Double, y: Double, height: Double = 0.075,
                                    white: Double) -> SubtitleTextSelector.Observation {
        SubtitleTextSelector.Observation(text: text,
            bounds: CGRect(x: x - 0.055, y: y - height / 2, width: 0.11, height: height),
            whiteFraction: white)
    }
}
