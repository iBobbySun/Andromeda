//
//  DouglasPeucker.swift
//  AndromedaCore
//
//  Polyline simplification for large GPX tracks, moved from SavedRouteManager.
//

import CoreLocation
import Foundation

public enum DouglasPeucker {
    public static func simplify(
        _ points: [CLLocationCoordinate2D],
        toleranceMeters: Double
    ) -> [CLLocationCoordinate2D] {
        guard points.count > 2 else { return points }

        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end - start > 1 else { continue }
            var maxDist = 0.0
            var index = start

            for i in (start + 1)..<end {
                let d = perpendicularDistanceMeters(points[i], lineStart: points[start], lineEnd: points[end])
                if d > maxDist {
                    maxDist = d
                    index = i
                }
            }

            if maxDist > toleranceMeters {
                keep[index] = true
                stack.append((start, index))
                stack.append((index, end))
            }
        }

        return points.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    private static func perpendicularDistanceMeters(
        _ p: CLLocationCoordinate2D,
        lineStart a: CLLocationCoordinate2D,
        lineEnd b: CLLocationCoordinate2D
    ) -> Double {
        let midLatRad = a.latitude * .pi / 180.0
        let metersPerLat = 111_320.0
        let metersPerLon = 111_320.0 * max(cos(midLatRad), 0.01)

        let px = (p.longitude - a.longitude) * metersPerLon
        let py = (p.latitude - a.latitude) * metersPerLat
        let bx = (b.longitude - a.longitude) * metersPerLon
        let by = (b.latitude - a.latitude) * metersPerLat

        let lenSq = bx * bx + by * by
        guard lenSq > 0 else { return hypot(px, py) }

        let t = max(0.0, min(1.0, (px * bx + py * by) / lenSq))
        let projX = t * bx
        let projY = t * by
        return hypot(px - projX, py - projY)
    }
}
