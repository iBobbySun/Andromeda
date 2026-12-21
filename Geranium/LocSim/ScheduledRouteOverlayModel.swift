//
//  ScheduledRouteOverlayModel.swift
//  Andromeda
//
//  Owns the map polyline cache for the daemon-driven scheduled route that is
//  currently being played, and decides when a newly observed route should be
//  auto-framed on the map.
//

import Combine
import Foundation
import MapKit
import AndromedaCore

@MainActor
final class ScheduledRouteOverlayModel: ObservableObject {
    @Published private(set) var polyline: MKPolyline?
    @Published private(set) var polylineVersion: Int = 0

    private var cachedTaskID: String?
    private var autoFramedTaskID: String?

    /// Synchronizes the cached overlay with the daemon's active route.
    /// Returns a polyline that should be framed on the map when a new route
    /// is first observed while no app-driven route is simulating.
    @discardableResult
    func sync(
        activeRoute: ScheduledLocationManager.ActiveDaemonRoute?,
        scheduleManager: ScheduledLocationManager,
        isRouteSimulating: Bool
    ) -> MKPolyline? {
        guard let active = activeRoute else {
            if cachedTaskID != nil || polyline != nil {
                cachedTaskID = nil
                polyline = nil
                autoFramedTaskID = nil
                polylineVersion += 1
            }
            return nil
        }

        if cachedTaskID == active.taskID, polyline != nil {
            return nil
        }

        guard let uuid = UUID(uuidString: active.taskID) else { return nil }
        let wgsCoords = scheduleManager.loadRouteCoordinates(for: uuid)
        guard wgsCoords.count >= 2 else { return nil }

        var mapCoords = wgsCoords.map { CoordTransform.wgs84ToMap($0, mode: .current) }
        let newPolyline = MKPolyline(coordinates: &mapCoords, count: mapCoords.count)
        cachedTaskID = active.taskID
        polyline = newPolyline
        polylineVersion += 1

        if autoFramedTaskID != active.taskID && !isRouteSimulating {
            autoFramedTaskID = active.taskID
            return newPolyline
        }
        return nil
    }
}
