import Foundation
import CoreLocation

struct MapMark: Identifiable {
    var id = UUID()
    var creatorUserID: UUID? = nil
    var serverID: UUID? = nil
    var name: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension MapMark {
    init(_ dto: MarkDTO) {
        id = dto.markID; serverID = dto.markID; creatorUserID = dto.creatorUserID; name = dto.name
        latitude = dto.latitude; longitude = dto.longitude
    }
}
