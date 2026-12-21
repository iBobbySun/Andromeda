//
//  SimulationService.swift
//  Andromeda
//
//  Coordinates system location injection with the observable SimulationState.
//

import CoreLocation
import Foundation

enum SimulationService {
    static let injector: LocationSimulating = CLSimulationInjector.shared

    /// Starts a location simulation at the specified location.
    static func start(location: CLLocation) {
        injector.start(at: location)
        SimulationState.publish(simulating: true, location: location)
        injector.postTimezoneUpdate()
    }

    /// Stops location simulation.
    static func stop() {
        injector.stop()
        SimulationState.publish(simulating: false)
        injector.postTimezoneUpdate()
    }
}
