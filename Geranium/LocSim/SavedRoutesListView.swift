//
//  SavedRoutesListView.swift
//  Andromeda
//
//  Shared saved routes list used by the Favorites tab and the route picker sheet.
//

import SwiftUI
import AndromedaCore

// MARK: - Shared Saved Routes List View

struct SavedRoutesListView: View {
    enum Mode {
        case favorites(onSelectRoute: (SavedRoute, Bool) -> Void)
        case picker(onPickRoute: (SavedRoute) -> Void)
    }

    @ObservedObject var savedRouteManager: SavedRouteManager = .shared
    @Binding var editMode: EditMode
    let mode: Mode
    let onEditRoute: (SavedRoute) -> Void

    private var isReordering: Bool {
        editMode == .active
    }

    private var emptySubtitle: LocalizedStringKey {
        switch mode {
        case .favorites:
            return "Open Route Navigation to calculate a route or import a GPX file, then tap Save."
        case .picker:
            return "Calculate a route or import a GPX file, then tap Save."
        }
    }

    var body: some View {
        Group {
            if savedRouteManager.routes.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "map")
                        .font(.system(size: 50))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("No Saved Routes")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(emptySubtitle)
                        .font(.caption)
                        .foregroundColor(.secondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                }
            } else {
                List {
                    ForEach(savedRouteManager.routes) { route in
                        routeRow(route)
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    savedRouteManager.delete(id: route.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    onEditRoute(route)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.indigo)
                            }
                            .contextMenu {
                                routeContextMenu(route)
                            }
                    }
                    .onMove { from, to in
                        savedRouteManager.move(fromOffsets: from, toOffset: to)
                    }
                }
                .environment(\.editMode, $editMode)
                .listStyle(.insetGrouped)
            }
        }
        .onChange(of: savedRouteManager.routes.count) { count in
            if count < 2 && editMode == .active {
                editMode = .inactive
            }
        }
    }

    @ViewBuilder
    private func routeRow(_ route: SavedRoute) -> some View {
        HStack(spacing: 12) {
            Button(action: {
                guard !isReordering else { return }
                switch mode {
                case .favorites(let onSelectRoute):
                    onSelectRoute(route, true)
                case .picker(let onPickRoute):
                    onPickRoute(route)
                }
            }) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.indigo.opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: route.resolvedTravelMode.icon)
                            .font(.system(size: 18))
                            .foregroundColor(.indigo)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(route.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.primary)
                            Text(route.sourceType.localizedBadge)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.indigo.opacity(0.15))
                                .foregroundColor(.indigo)
                                .cornerRadius(4)
                        }

                        Text("\(route.distanceText) · \(route.resolvedTravelMode.localizedName) · \(route.coordinates.count) \(String(localized: "pts"))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            switch mode {
            case .favorites(let onSelectRoute):
                Button(action: {
                    guard !isReordering else { return }
                    onSelectRoute(route, false)
                }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14))
                        .foregroundColor(.orange)
                        .padding(8)
                        .background(Color.orange.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            case .picker:
                if !isReordering {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundColor(.indigo)
                }
            }
        }
    }

    @ViewBuilder
    private func routeContextMenu(_ route: SavedRoute) -> some View {
        switch mode {
        case .favorites(let onSelectRoute):
            Button {
                onSelectRoute(route, true)
            } label: {
                Label("Start Navigation", systemImage: "play.fill")
            }
            Button {
                onSelectRoute(route, false)
            } label: {
                Label("Open in Navigation Panel", systemImage: "slider.horizontal.3")
            }
            Button {
                onEditRoute(route)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
        case .picker(let onPickRoute):
            Button {
                onPickRoute(route)
            } label: {
                Label("Open in Navigation Panel", systemImage: "arrow.down.circle.fill")
            }
            Button {
                onEditRoute(route)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                savedRouteManager.delete(id: route.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
