/// Why TotalFit could not prepare or break a paragraph.
public enum TotalFitError: Error, Equatable, Sendable {
    /// A line width was zero, negative, or not finite, or no width was given.
    case invalidWidth(Double)
    /// The measure closure returned a negative or non-finite width for a piece of text.
    case invalidMeasurement(text: String, width: Double)
    /// A `BreakPolicy` value was out of range.
    case invalidPolicy(String)
}
