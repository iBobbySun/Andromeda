//
//  GPXParser.swift
//  AndromedaCore
//
//  Developed by son3ra1n.
//

import Foundation
import CoreLocation

public final class GPXParser: NSObject, XMLParserDelegate {
    private var waypoints: [GPXWaypoint] = []
    private var trackPoints: [CLLocationCoordinate2D] = []
    private var currentElement = ""
    private var currentName = ""
    private var currentDesc = ""
    private var currentLat: Double?
    private var currentLon: Double?

    public struct GPXWaypoint {
        public let name: String
        public let description: String
        public let coordinate: CLLocationCoordinate2D

        public init(name: String, description: String, coordinate: CLLocationCoordinate2D) {
            self.name = name
            self.description = description
            self.coordinate = coordinate
        }
    }

    public struct GPXResult {
        public let waypoints: [GPXWaypoint]
        public let trackPoints: [CLLocationCoordinate2D]
        public let name: String

        public init(waypoints: [GPXWaypoint], trackPoints: [CLLocationCoordinate2D], name: String) {
            self.waypoints = waypoints
            self.trackPoints = trackPoints
            self.name = name
        }

        public var allCoordinates: [CLLocationCoordinate2D] {
            if !trackPoints.isEmpty { return trackPoints }
            return waypoints.map { $0.coordinate }
        }

        public var isEmpty: Bool {
            return waypoints.isEmpty && trackPoints.isEmpty
        }
    }

    public static func parse(data: Data) -> GPXResult? {
        let parser = GPXParser()
        return parser.parseData(data)
    }

    public static func parse(url: URL) -> GPXResult? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return parse(data: data)
    }

    private func parseData(_ data: Data) -> GPXResult? {
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = self

        guard xmlParser.parse() else { return nil }

        return GPXResult(
            waypoints: waypoints,
            trackPoints: trackPoints,
            name: "GPX Route"
        )
    }

    // MARK: - XMLParserDelegate

    public func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        currentElement = elementName

        switch elementName {
        case "wpt", "trkpt", "rtept":
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                currentLat = lat
                currentLon = lon
            }
            currentName = ""
            currentDesc = ""
        default:
            break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        switch currentElement {
        case "name": currentName += trimmed
        case "desc": currentDesc += trimmed
        default: break
        }
    }

    public func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard let lat = currentLat, let lon = currentLon else { return }
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)

        switch elementName {
        case "wpt":
            waypoints.append(GPXWaypoint(
                name: currentName.isEmpty ? "Waypoint \(waypoints.count + 1)" : currentName,
                description: currentDesc,
                coordinate: coordinate
            ))
            currentLat = nil
            currentLon = nil

        case "trkpt", "rtept":
            trackPoints.append(coordinate)
            currentLat = nil
            currentLon = nil

        default:
            break
        }

        currentElement = ""
    }
}
