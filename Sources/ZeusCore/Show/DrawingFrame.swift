import Foundation

public enum DrawingFrame {
    public static func request(subject: String) -> String { "" }
    public static func page(reply: String) throws(DrawingPage.Rejection) -> DrawingPage { throw DrawingPage.Rejection(refusals: []) }
}
