//
//  SavedRoutesPickerSheet.swift
//  Andromeda
//

import SwiftUI
import AndromedaCore

struct SavedRoutesPickerSheet: View {
    let onPickRoute: (SavedRoute) -> Void
    let onClose: () -> Void

    @ObservedObject private var savedRouteManager = SavedRouteManager.shared
    @ObservedObject private var scheduleManager = ScheduledLocationManager.shared
    @State private var listEditMode: EditMode = .inactive
    @State private var routeBeingEdited: SavedRoute? = nil

    private var isReordering: Bool {
        listEditMode == .active
    }

    var body: some View {
        NavigationView {
            SavedRoutesListView(
                savedRouteManager: savedRouteManager,
                editMode: $listEditMode,
                mode: .picker(onPickRoute: onPickRoute),
                onEditRoute: { route in
                    routeBeingEdited = route
                }
            )
            .navigationTitle("Saved Routes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { onClose() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if savedRouteManager.routes.count >= 2 {
                        Button(action: {
                            withAnimation {
                                listEditMode = isReordering ? .inactive : .active
                            }
                        }) {
                            Text(isReordering ? "Done" : "Sort")
                                .fontWeight(isReordering ? .semibold : .regular)
                        }
                    }
                }
            }
            .sheet(item: $routeBeingEdited) { route in
                EditRouteSheet(route: route) { updatedRoute in
                    savedRouteManager.update(updatedRoute)
                }
            }
        }
    }
}
