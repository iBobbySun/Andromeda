//
//  LocationSimulator.swift
//  Andromeda
//
//  System-level location injection through the private CLSimulationManager API.
//

import CoreLocation
import Foundation

protocol LocationSimulating {
    func start(at location: CLLocation)
    func stop()
    func postTimezoneUpdate()
}

final class CLSimulationInjector: LocationSimulating {
    static let shared = CLSimulationInjector()

    private let simManager = CLSimulationManager()

    func start(at location: CLLocation) {
        simManager.stopLocationSimulation()
        simManager.clearSimulatedLocations()
        simManager.appendSimulatedLocation(location)
        simManager.flush()
        simManager.startLocationSimulation()
    }

    func stop() {
        simManager.stopLocationSimulation()
        simManager.clearSimulatedLocations()
        simManager.flush()
    }

    /// Notifies the system that the timezone may need to be refreshed.
    func postTimezoneUpdate() {
        CFNotificationCenterPostNotificationWithOptions(
            CFNotificationCenterGetDarwinNotifyCenter(),
            .init("AutomaticTimeZoneUpdateNeeded" as CFString),
            nil,
            nil,
            kCFNotificationDeliverImmediately
        )
    }
}
