//
//  RouteInterpolator.swift
//  AndromedaCore
//
//  Polyline geometry shared with the Objective-C daemon route player
//  (RHHaversineMeters / RHRouteCoordinateAtDistance in RootHelper/RHRouteMath.m).
//

import CoreLocation
import Foundation

public struct RoutePosition: Equatable {
    public let latitude: Double
    public let longitude: Double
    public let progress: Double
    public let finished: Bool

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public init(latitude: Double, longitude: Double, progress: Double, finished: Bool) {
        self.latitude = latitude
        self.longitude = longitude
        self.progress = progress
        self.finished = finished
    }
}

public enum RouteInterpolator {

    /// Great-circle distance in meters, matching the daemon's haversine formula (R = 6371000 m).
    public static func distanceMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let radius = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let rLat1 = a.latitude * .pi / 180.0
        let rLat2 = b.latitude * .pi / 180.0
        let sinHalfLat = sin(dLat / 2.0)
        let sinHalfLon = sin(dLon / 2.0)
        let h = sinHalfLat * sinHalfLat + cos(rLat1) * cos(rLat2) * sinHalfLon * sinHalfLon
        let c = 2.0 * atan2(sqrt(h), sqrt(max(0.0, 1.0 - h)))
        return radius * c
    }

    /// Cumulative distance from the first point to each point in `coordinates`.
    public static func cumulativeDistances(for coordinates: [CLLocationCoordinate2D]) -> [Double] {
        guard !coordinates.isEmpty else { return [] }
        var cumulative = [Double](repeating: 0, count: coordinates.count)
        guard coordinates.count > 1 else { return cumulative }
        for index in 1..<coordinates.count {
            cumulative[index] = cumulative[index - 1] + distanceMeters(from: coordinates[index - 1], to: coordinates[index])
        }
        return cumulative
    }

    public static func totalDistance(of coordinates: [CLLocationCoordinate2D]) -> Double {
        guard coordinates.count >= 2 else { return 0 }
        return cumulativeDistances(for: coordinates).last ?? 0
    }

    /// Locates the point at `targetDistance` along the polyline by walking cumulative distances.
    /// Semantics mirror the daemon's `coordinateAtDistance:outProgress:outFinished:`.
    public static func position(
        atDistance targetDistance: Double,
        along coordinates: [CLLocationCoordinate2D],
        cumulativeDistances precomputed: [Double]? = nil
    ) -> RoutePosition {
        guard coordinates.count >= 2 else {
            return RoutePosition(latitude: 0, longitude: 0, progress: 1, finished: true)
        }
        let cumulative = (precomputed?.count == coordinates.count ? precomputed : nil) ?? cumulativeDistances(for: coordinates)
        let totalDistance = cumulative.last ?? 0

        if totalDistance <= 0 || targetDistance >= totalDistance {
            let last = coordinates[coordinates.count - 1]
            return RoutePosition(latitude: last.latitude, longitude: last.longitude, progress: 1, finished: true)
        }

        if targetDistance <= 0 {
            let first = coordinates[0]
            return RoutePosition(latitude: first.latitude, longitude: first.longitude, progress: 0, finished: false)
        }

        var lo = 0
        var hi = coordinates.count - 1
        while lo + 1 < hi {
            let mid = lo + (hi - lo) / 2
            if cumulative[mid] <= targetDistance {
                lo = mid
            } else {
                hi = mid
            }
        }

        let d0 = cumulative[lo]
        let d1 = cumulative[hi]
        let segment = d1 - d0
        var t = segment > 0 ? (targetDistance - d0) / segment : 0
        t = min(1.0, max(0.0, t))

        let latitude = coordinates[lo].latitude + (coordinates[hi].latitude - coordinates[lo].latitude) * t
        let longitude = coordinates[lo].longitude + (coordinates[hi].longitude - coordinates[lo].longitude) * t
        let progress = min(1.0, max(0.0, targetDistance / max(totalDistance, 1.0)))
        return RoutePosition(latitude: latitude, longitude: longitude, progress: progress, finished: false)
    }

    /// Pre-samples the polyline every `speed * interval` meters for fixed-rate playback.
    public static func interpolateRoute(
        coords: [CLLocationCoordinate2D],
        speed: Double,
        interval: TimeInterval
    ) -> [CLLocationCoordinate2D] {
        guard coords.count >= 2 else { return coords }
        let stepDistance = speed * interval
        let cumulative = cumulativeDistances(for: coords)
        let total = cumulative.last ?? 0
        guard stepDistance > 0, total > 0 else {
            return [coords[0], coords[coords.count - 1]]
        }

        var result: [CLLocationCoordinate2D] = [coords[0]]
        var sampleIndex = 1.0
        while sampleIndex * stepDistance <= total {
            let position = position(
                atDistance: sampleIndex * stepDistance,
                along: coords,
                cumulativeDistances: cumulative
            )
            result.append(position.coordinate)
            sampleIndex += 1.0
        }
        result.append(coords[coords.count - 1])
        return result
    }
}
