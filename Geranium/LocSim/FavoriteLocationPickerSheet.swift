//
//  FavoriteLocationPickerSheet.swift
//  Andromeda
//

import SwiftUI
import AndromedaCore

enum FavoritePickerTarget: Int, Identifiable {
    case start
    case end

    var id: Int { rawValue }
}

struct SavedLocationItem: Identifiable {
    let id: Int
    let name: String
    let lat: Double
    let long: Double
}

struct FavoriteLocationPickerSheet: View {
    let title: String
    let accentColor: Color
    let onSelect: (SavedLocationItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [SavedLocationItem] = []
    @State private var searchText: String = ""

    private var filteredItems: [SavedLocationItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationView {
            Group {
                if items.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "star.slash")
                            .font(.system(size: 46))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("No Saved Locations")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("Save locations in Favorites first, then pick them here.")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                } else if filteredItems.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("No matching locations")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                } else {
                    List(filteredItems) { item in
                        Button(action: {
                            onSelect(item)
                            dismiss()
                        }) {
                            HStack(spacing: 12) {
                                Image(systemName: iconName(for: item.name))
                                    .foregroundColor(accentColor)
                                    .frame(width: 34, height: 34)
                                    .background(accentColor.opacity(0.12))
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text(String(format: "%.5f, %.5f", item.lat, item.long))
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }

                                Spacer()

                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundColor(accentColor)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(text: $searchText, prompt: Text("Search saved locations..."))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                items = FavoriteStore.shared.load().enumerated().map { index, place in
                    return SavedLocationItem(id: index, name: place.name, lat: place.latitude, long: place.longitude)
                }
            }
        }
    }

    private func iconName(for name: String) -> String {
        switch name {
        case "Home": return "house.fill"
        case "Work": return "briefcase.fill"
        case "Gym": return "figure.run"
        case "School": return "graduationcap.fill"
        default: return "mappin.circle.fill"
        }
    }
}
