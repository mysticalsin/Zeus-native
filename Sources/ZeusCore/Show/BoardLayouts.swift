import Foundation

/// The plot's domain and ticks. Stub.
public struct BoardPlotScale: Equatable, Sendable {
    public var lower: Double = 0
    public var upper: Double = 1
    public var ticks: [Double] = []

    public static func x(_ spec: PlotSpec) -> BoardPlotScale { BoardPlotScale() }
    public static func y(_ spec: PlotSpec) -> BoardPlotScale { BoardPlotScale() }
}
