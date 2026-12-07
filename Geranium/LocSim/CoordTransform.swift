//
//  CoordTransform.swift
//  Andromeda
//
//  Created by acg7878 on 28.07.25.
//

import CoreLocation
import Foundation

/// Supported coordinate reference systems for manual input and GPX import.
enum CoordinateSystem: String, CaseIterable, Codable, Identifiable {
    case wgs84 = "wgs84"
    case gcj02 = "gcj02"
    case bd09 = "bd09"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .wgs84: return "WGS-84"
        case .gcj02: return "GCJ-02"
        case .bd09: return "BD-09"
        }
    }

    var localizedDisplayName: String {
        switch self {
        case .wgs84: return String(localized: "WGS-84 (GPS / Overseas / Standard GPX)")
        case .gcj02: return String(localized: "GCJ-02 (Amap / Tencent / Apple China)")
        case .bd09: return String(localized: "BD-09 (Baidu Maps)")
        }
    }
}

/// Strategy for handling Apple Maps GCJ-02 offset in Mainland China vs overseas.
enum ChinaCorrectionMode: String, CaseIterable, Codable, Identifiable {
    case auto = "auto"
    case off = "off"
    case always = "always"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto: return String(localized: "Auto (Mainland China Only)")
        case .off: return String(localized: "Off (Pure WGS-84)")
        case .always: return String(localized: "Always On (Force GCJ-02)")
        }
    }

    private static let suiteName = "group.live.cclerc.geraniumBookmarks"
    private static let storageKey = "chinaCorrectionMode"

    static var current: ChinaCorrectionMode {
        get {
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
            if let raw = defaults.string(forKey: storageKey),
               let mode = ChinaCorrectionMode(rawValue: raw) {
                return mode
            }
            return .auto
        }
        set {
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
            defaults.set(newValue.rawValue, forKey: storageKey)
        }
    }
}

/// A utility for converting coordinates between WGS-84, GCJ-02, and BD-09,
/// with accurate Mainland China boundary checks for overseas compatibility.
struct CoordTransform {

    // MARK: - Geodetic Constants

    /// Semi-major axis of the Krasovsky 1940 ellipsoid, used for GCJ-02.
    private static let krasovskySemiMajorAxis = 6378245.0

    /// Squared eccentricity of the Krasovsky/WGS-84 ellipsoid used in GCJ-02.
    private static let wgs84EccentricitySquared = 0.00669342162296594323

    /// Constant used in BD-09 <-> GCJ-02 polar transformation.
    private static let xPi = Double.pi * 3000.0 / 180.0

    // MARK: - Unified Boundary APIs

    static func shouldApplyChinaCorrection(
        for coordinate: CLLocationCoordinate2D,
        mode: ChinaCorrectionMode = .current
    ) -> Bool {
        switch mode {
        case .off:
            return false
        case .always:
            return true
        case .auto:
            return isInMainlandChina(coordinate)
        }
    }

    /// Converts a coordinate obtained from Apple MapKit (tap / search / directions) to WGS-84.
    static func mapToWgs84(
        _ mapCoordinate: CLLocationCoordinate2D,
        mode: ChinaCorrectionMode = .current
    ) -> CLLocationCoordinate2D {
        guard shouldApplyChinaCorrection(for: mapCoordinate, mode: mode) else {
            return mapCoordinate
        }
        return reverseGeocode(mapCoordinate)
    }

    /// Converts a WGS-84 coordinate to Apple MapKit display coordinate (GCJ-02 in Mainland China, unchanged overseas).
    static func wgs84ToMap(
        _ wgsCoordinate: CLLocationCoordinate2D,
        mode: ChinaCorrectionMode = .current
    ) -> CLLocationCoordinate2D {
        guard shouldApplyChinaCorrection(for: wgsCoordinate, mode: mode) else {
            return wgsCoordinate
        }
        return geocode(wgsCoordinate)
    }

    /// Converts a coordinate from a user-selected CRS into WGS-84.
    static func toWgs84(
        _ coordinate: CLLocationCoordinate2D,
        from crs: CoordinateSystem
    ) -> CLLocationCoordinate2D {
        switch crs {
        case .wgs84:
            return coordinate
        case .gcj02:
            return gcj02ToWgs84(coordinate)
        case .bd09:
            return bd09ToWgs84(coordinate)
        }
    }

    /// Converts GCJ-02 (Mars Coordinates) to WGS-84 (World Geodetic System).
    static func gcj02ToWgs84(_ gcjCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if !isInMainlandChina(gcjCoordinate) {
            return gcjCoordinate
        }
        return reverseGeocode(gcjCoordinate)
    }

    /// Converts WGS-84 (World Geodetic System) to GCJ-02 (Mars Coordinates).
    static func wgs84ToGcj02(_ wgsCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if !isInMainlandChina(wgsCoordinate) {
            return wgsCoordinate
        }
        return geocode(wgsCoordinate)
    }

    /// Converts BD-09 (Baidu) to GCJ-02 (Mars).
    static func bd09ToGcj02(_ bdCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = bdCoordinate.longitude - 0.0065
        let y = bdCoordinate.latitude - 0.006
        let z = sqrt(x * x + y * y) - 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) - 0.000003 * cos(x * xPi)
        return CLLocationCoordinate2D(
            latitude: z * sin(theta),
            longitude: z * cos(theta)
        )
    }

    /// Converts GCJ-02 (Mars) to BD-09 (Baidu).
    static func gcj02ToBd09(_ gcjCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = gcjCoordinate.longitude
        let y = gcjCoordinate.latitude
        let z = sqrt(x * x + y * y) + 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) + 0.000003 * cos(x * xPi)
        return CLLocationCoordinate2D(
            latitude: z * sin(theta) + 0.006,
            longitude: z * cos(theta) + 0.0065
        )
    }

    /// Converts BD-09 (Baidu) directly to WGS-84.
    static func bd09ToWgs84(_ bdCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let gcj = bd09ToGcj02(bdCoordinate)
        if !isInMainlandChina(gcj) {
            return bdCoordinate
        }
        return reverseGeocode(gcj)
    }

    /// Converts WGS-84 directly to BD-09 (Baidu).
    static func wgs84ToBd09(_ wgsCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if !isInMainlandChina(wgsCoordinate) {
            return wgsCoordinate
        }
        return gcj02ToBd09(geocode(wgsCoordinate))
    }

    /// Parses pasted coordinate strings like "39.9042, 116.4074", "39.9042，116.4074", or "39.9042 116.4074".
    static func parseCoordinateString(_ text: String) -> (lat: Double, lon: Double)? {
        let cleaned = text
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: "（", with: "")
            .replacingOccurrences(of: "）", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let parts: [String]
        if cleaned.contains(",") {
            parts = cleaned.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            parts = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }

        guard parts.count == 2,
              let lat = Double(parts[0]),
              let lon = Double(parts[1]),
              lat >= -90 && lat <= 90,
              lon >= -180 && lon <= 180 else {
            return nil
        }
        return (lat, lon)
    }

    // MARK: - Core Transformation Logic

    /// Forward geocoding: Applies the GCJ-02 offset to a WGS-84 coordinate.
    private static func geocode(_ wgsCoordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        var adjustedCoordinate = wgsCoordinate
        var latOffset = transformLatitude(
            x: wgsCoordinate.longitude - 105.0, y: wgsCoordinate.latitude - 35.0)
        var lonOffset = transformLongitude(
            x: wgsCoordinate.longitude - 105.0, y: wgsCoordinate.latitude - 35.0)

        let radLat = wgsCoordinate.latitude / 180.0 * Double.pi
        var magic = sin(radLat)
        magic = 1 - wgs84EccentricitySquared * magic * magic
        let sqrtMagic = sqrt(magic)

        latOffset =
            (latOffset * 180.0)
            / ((krasovskySemiMajorAxis * (1 - wgs84EccentricitySquared)) / (magic * sqrtMagic)
                * Double.pi)
        lonOffset =
            (lonOffset * 180.0) / (krasovskySemiMajorAxis / sqrtMagic * cos(radLat) * Double.pi)

        adjustedCoordinate.latitude += latOffset
        adjustedCoordinate.longitude += lonOffset

        return adjustedCoordinate
    }

    /// High-precision iterative reverse geocoding (< 0.01m error).
    private static func reverseGeocode(_ gcjCoordinate: CLLocationCoordinate2D)
        -> CLLocationCoordinate2D
    {
        var wgsLat = gcjCoordinate.latitude
        var wgsLon = gcjCoordinate.longitude
        let threshold = 1e-7

        for _ in 0..<20 {
            let estimatedGcj = geocode(CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon))
            let dLat = estimatedGcj.latitude - gcjCoordinate.latitude
            let dLon = estimatedGcj.longitude - gcjCoordinate.longitude
            wgsLat -= dLat
            wgsLon -= dLon
            if abs(dLat) < threshold && abs(dLon) < threshold {
                break
            }
        }

        return CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon)
    }

    // MARK: - Mainland China Geofence

    private typealias Point = (lat: Double, lon: Double)

    /// Mainland China border + coastline polygon (excludes Korea, Japan, Vietnam, India, etc.).
    private static let mainlandPolygon: [Point] = [
        (53.56, 122.37), (53.30, 124.20), (51.50, 126.90), (50.25, 127.52),
        (49.40, 129.50), (48.00, 130.80), (47.70, 132.60), (48.37, 135.08),
        (47.10, 134.10), (45.20, 133.10), (44.39, 131.16), (42.42, 130.68),
        (41.40, 128.18), (40.50, 126.20), (39.80, 124.16), (38.72, 121.13),
        (39.40, 121.40), (40.80, 122.10), (39.90, 119.65), (39.00, 117.85),
        (37.80, 119.20), (37.45, 122.72), (36.80, 122.50), (36.00, 120.40),
        (34.75, 119.50), (33.40, 120.70), (31.50, 122.00), (30.90, 122.05),
        (29.85, 122.45), (28.50, 121.70), (27.80, 121.15), (26.10, 119.95),
        (24.85, 119.00), (24.40, 118.20), (23.30, 116.80), (22.70, 115.60),
        (22.46, 114.56), (22.56, 114.48), (22.548, 114.225), (22.532, 114.113),
        (22.517, 114.069), (22.495, 113.945), (22.475, 113.905), (22.55, 113.84),
        (22.75, 113.62), (22.30, 113.62), (22.215, 113.550), (22.10, 113.52),
        (21.85, 113.00), (21.55, 111.80), (20.22, 110.42), (20.24, 109.90),
        (21.45, 109.10), (21.53, 107.98), (21.97, 106.75), (22.90, 105.80),
        (22.51, 103.96), (22.45, 102.10), (21.15, 101.50), (22.00, 99.60),
        (23.98, 97.85), (25.50, 98.20), (27.50, 98.30), (28.20, 97.00),
        (27.80, 91.90), (27.40, 88.90), (27.98, 85.98), (29.20, 82.80),
        (30.15, 81.20), (32.70, 79.40), (35.50, 77.80), (36.85, 75.43),
        (38.50, 73.50), (39.70, 73.92), (40.55, 75.40), (42.20, 80.20),
        (44.20, 80.40), (45.18, 82.58), (46.75, 82.95), (49.10, 87.30),
        (48.30, 89.50), (45.00, 91.00), (42.80, 96.20), (41.80, 105.00),
        (43.65, 111.98), (45.00, 118.00), (47.80, 115.50), (49.60, 117.45),
        (51.80, 120.20)
    ]

    /// Hainan Island polygon.
    private static let hainanPolygon: [Point] = [
        (20.15, 110.35), (20.00, 111.05), (19.20, 110.65),
        (18.60, 110.35), (18.18, 109.75), (18.20, 109.10),
        (18.75, 108.62), (19.50, 108.90), (19.95, 109.55)
    ]

    /// Hong Kong SAR exclusion polygon (keeps Shenzhen inside Mainland China).
    private static let hongKongPolygon: [Point] = [
        (22.565, 114.480), (22.548, 114.225), (22.531, 114.113),
        (22.515, 114.069), (22.500, 114.020), (22.482, 113.945),
        (22.455, 113.820), (22.140, 113.820), (22.140, 114.480)
    ]

    /// Macau SAR exclusion polygon (keeps Zhuhai inside Mainland China).
    private static let macauPolygon: [Point] = [
        (22.216, 113.525), (22.216, 113.605),
        (22.105, 113.605), (22.105, 113.525)
    ]

    /// Checks whether the coordinate is inside Mainland China (excluding HK, Macau, Taiwan & overseas).
    static func isInMainlandChina(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let lat = coordinate.latitude
        let lon = coordinate.longitude

        // Fast bounding-box rejection
        if lon < 72.004 || lon > 135.5 || lat < 18.0 || lat > 53.6 {
            return false
        }

        // Explicit Taiwan exclusion
        if lon >= 119.3 && lon <= 122.1 && lat >= 21.8 && lat <= 25.4 {
            return false
        }

        // Explicit Hong Kong & Macau exclusions
        if isPoint((lat, lon), inside: hongKongPolygon) || isPoint((lat, lon), inside: macauPolygon) {
            return false
        }

        return isPoint((lat, lon), inside: mainlandPolygon) || isPoint((lat, lon), inside: hainanPolygon)
    }

    /// Backwards-compatible helper: returns true when outside Mainland China.
    static func isOutOfChina(_ coordinate: CLLocationCoordinate2D) -> Bool {
        return !isInMainlandChina(coordinate)
    }

    private static func isPoint(_ point: Point, inside polygon: [Point]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let xi = polygon[i].lon
            let yi = polygon[i].lat
            let xj = polygon[j].lon
            let yj = polygon[j].lat

            let intersects = ((yi > point.lat) != (yj > point.lat))
                && (point.lon < (xj - xi) * (point.lat - yi) / (yj - yi) + xi)
            if intersects {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    private static func transformLatitude(x: Double, y: Double) -> Double {
        var lat = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        lat += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        lat += (20.0 * sin(y * Double.pi) + 40.0 * sin(y / 3.0 * Double.pi)) * 2.0 / 3.0
        lat += (160.0 * sin(y / 12.0 * Double.pi) + 320 * sin(y * Double.pi / 30.0)) * 2.0 / 3.0
        return lat
    }

    private static func transformLongitude(x: Double, y: Double) -> Double {
        var lon = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        lon += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        lon += (20.0 * sin(x * Double.pi) + 40.0 * sin(x / 3.0 * Double.pi)) * 2.0 / 3.0
        lon += (150.0 * sin(x / 12.0 * Double.pi) + 300.0 * sin(x / 30.0 * Double.pi)) * 2.0 / 3.0
        return lon
    }
}
