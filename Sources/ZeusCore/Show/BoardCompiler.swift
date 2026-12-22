import Foundation

/// Stub.
public enum BoardCompiler {
    public static func textScale(_ style: BoardTextStyle) -> Double { 1 }

    public static func compile(_ script: BoardScript, measure: any BoardTextMeasuring) -> BoardCompilation {
        BoardCompilation(drawing: BoardDrawing(beatCount: script.beats.count))
    }
}
