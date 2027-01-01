import CoreLocation

/// The straight line to the customer, not the way along the streets.
enum Distance {
    static func text(from position: LocationModel.Position, to order: Order) -> String {
        let meters = CLLocation(latitude: position.latitude, longitude: position.longitude)
            .distance(from: CLLocation(latitude: order.lat, longitude: order.lon))
        return text(meters: meters, isPrecise: position.isPrecise)
    }

    static func text(meters: Double, isPrecise: Bool) -> String {
        // An approximate position may be off by kilometres, so meters would be a lie.
        guard isPrecise else { return "Около \(number(max(1, meters / 1000), digits: 0)) км" }
        let tens = (meters / 10).rounded() * 10
        if tens < 1000 { return "\(Int(tens)) м" }
        return "\(number(meters / 1000, digits: meters < 9950 ? 1 : 0)) км"
    }

    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(
            .number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "ru_RU")))
    }
}

extension Order {
    /// The dispatcher may leave the coordinates out, the server then sends zeros.
    var hasCoordinates: Bool { lat != 0 || lon != 0 }
}
