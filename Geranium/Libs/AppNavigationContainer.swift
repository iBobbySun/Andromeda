//
//  AppNavigationContainer.swift
//  Andromeda
//
//  Shared navigation root: NavigationStack on iOS 16+, NavigationView on iOS 15.
//

import SwiftUI

struct AppNavigationContainer<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack(root: content)
        } else {
            NavigationView(content: content)
                .navigationViewStyle(.stack)
        }
    }
}
