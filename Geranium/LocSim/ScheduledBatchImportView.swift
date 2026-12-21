//
//  ScheduledBatchImportView.swift
//  Andromeda
//
//  Batch import UI for pasting, validating, previewing, and importing scheduled
//  location and route tasks using a plain-text template.
//

import SwiftUI
import CoreLocation
import AndromedaCore

struct ScheduledBatchImportView: View {
    let existingTasks: [ScheduledLocation]
    var hasRunningTask: Bool = false
    var runningTaskName: String? = nil
    let onImport: ([(task: ScheduledLocation, routeCoordinates: [CLLocationCoordinate2D]?)], Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var inputText: String = ""
    @State private var importMode: BatchImportMode = .append
    @State private var defaultCRS: CoordinateSystem = .wgs84
    @State private var favorites: [FavoritePlaceRecord] = []
    @State private var validationResult: BatchValidationResult? = nil
    @State private var isTextDirty: Bool = false
    @State private var isValidating: Bool = false
    @State private var routeProgressText: String = ""
    @State private var showFavoritesDisclosure: Bool = false
    @State private var copiedFavoriteName: String? = nil
    @State private var showReplaceConfirmAlert: Bool = false
    @State private var routeCalculator = ScheduledBatchRouteCalculator()

    private var canTriggerImport: Bool {
        validationResult?.canImport == true && !isTextDirty && !isValidating
    }

    var body: some View {
        NavigationView {
            Form {
                importOptionsSection
                inputSection
                favoritesReferenceSection
                if let result = validationResult {
                    validationResultSection(result)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Batch Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        routeCalculator.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(importButtonTitle) {
                        handleImportTap()
                    }
                    .disabled(!canTriggerImport)
                }
            }
            .onAppear {
                favorites = FavoritePlaceRecord.loadAll()
            }
            .onDisappear {
                routeCalculator.cancel()
            }
            .alert(
                String(localized: "Replace Existing Tasks?"),
                isPresented: $showReplaceConfirmAlert
            ) {
                Button(String(localized: "Replace"), role: .destructive) {
                    commitImport()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(String(
                    format: String(localized: "This will delete %lld existing task(s) and replace them with %lld imported task(s)."),
                    existingTasks.count,
                    validationResult?.items.count ?? 0
                ))
            }
        }
    }

    private var importButtonTitle: String {
        if let result = validationResult, result.canImport && !isTextDirty {
            return String(format: String(localized: "Import (%lld)"), result.items.count)
        }
        return String(localized: "Import")
    }

    // MARK: - Sections

    @ViewBuilder
    private var importOptionsSection: some View {
        Section(
            header: Text("Import Options"),
            footer: Text("Coordinates without a prefix use the default coordinate system above. You can override per entry with wgs84:, gcj02:, or bd09:.")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Import Mode", selection: $importMode) {
                    ForEach(BatchImportMode.allCases) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: importMode) { _ in
                    recheckConflictsIfReady()
                }

                if importMode == .replace && hasRunningTask {
                    Label(
                        String(localized: "A scheduled route is currently running. Stop it first before replacing existing tasks."),
                        systemImage: "exclamationmark.octagon.fill"
                    )
                    .font(.caption)
                    .foregroundColor(.red)
                } else if importMode == .replace && !existingTasks.isEmpty {
                    Label(
                        String(
                            format: String(localized: "Replace mode will remove all %lld existing task(s)."),
                            existingTasks.count
                        ),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundColor(.orange)
                }
            }

            Picker("Default CRS", selection: $defaultCRS) {
                ForEach(CoordinateSystem.allCases) { crs in
                    Text(crs.shortName).tag(crs)
                }
            }
            .onChange(of: defaultCRS) { _ in
                markDirtyAndCancel()
            }
        }
    }

    @ViewBuilder
    private var inputSection: some View {
        Section(header: Text("Schedule Text")) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        favorites = FavoritePlaceRecord.loadAll()
                        replaceInputText(ScheduledBatchImporter.sampleTemplate(favorites: favorites))
                    } label: {
                        Label("Template", systemImage: "doc.text")
                    }

                    Button {
                        if let text = UIPasteboard.general.string {
                            replaceInputText(text)
                        }
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }

                    if !existingTasks.isEmpty {
                        Button {
                            replaceInputText(ScheduledBatchImporter.exportTasks(existingTasks, favorites: favorites))
                        } label: {
                            Label("Export Current", systemImage: "square.and.arrow.up")
                        }
                    }

                    Button {
                        UIPasteboard.general.string = inputText
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .disabled(inputText.isEmpty)

                    Button(role: .destructive) {
                        replaceInputText("")
                        validationResult = nil
                        isTextDirty = false
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .disabled(inputText.isEmpty)
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.vertical, 2)
            }

            TextEditor(text: $inputText)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 200)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onChange(of: inputText) { _ in
                    markDirtyAndCancel()
                }

            Button {
                runValidation()
            } label: {
                HStack(spacing: 8) {
                    Spacer()
                    if isValidating {
                        ProgressView()
                        Text(routeProgressText.isEmpty ? String(localized: "Checking…") : routeProgressText)
                    } else {
                        Image(systemName: "checkmark.shield")
                        Text("Validate")
                    }
                    Spacer()
                }
                .font(.subheadline.weight(.semibold))
            }
            .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isValidating)
        }
    }

    @ViewBuilder
    private var favoritesReferenceSection: some View {
        Section {
            DisclosureGroup(
                isExpanded: $showFavoritesDisclosure,
                content: {
                    if favorites.isEmpty {
                        Text("No saved favorites yet. You can still enter coordinates directly.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(favorites) { fav in
                            Button {
                                UIPasteboard.general.string = fav.name
                                copiedFavoriteName = fav.name
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    if copiedFavoriteName == fav.name {
                                        copiedFavoriteName = nil
                                    }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(fav.name)
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                        Text(String(format: "%.5f, %.5f", fav.latitude, fav.longitude))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if copiedFavoriteName == fav.name {
                                        Label("Copied", systemImage: "checkmark")
                                            .font(.caption)
                                            .foregroundColor(.green)
                                    } else {
                                        Image(systemName: "doc.on.doc")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                },
                label: {
                    HStack {
                        Text("Available Favorites")
                        Spacer()
                        Text("\(favorites.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func validationResultSection(_ result: BatchValidationResult) -> some View {
        Section(header: Text("Validation Results")) {
            if isTextDirty {
                Label("Text modified — tap Validate again before importing.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.orange)
            }

            if result.items.isEmpty {
                Label("No task lines found. Add at least one task line.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: result.canImport ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundColor(result.canImport ? .green : .red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.canImport
                             ? String(format: String(localized: "Ready to import %lld task(s)"), result.items.count)
                             : String(localized: "Fix all errors before importing"))
                            .font(.subheadline.weight(.semibold))
                        Text(String(
                            format: String(localized: "Valid: %lld · Warnings: %lld · Errors: %lld"),
                            result.validLineCount,
                            result.warningLineCount,
                            result.errorLineCount
                        ))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)

                ForEach(result.items) { item in
                    validationRow(item)
                }
            }
        }
    }

    @ViewBuilder
    private func validationRow(_ item: BatchParsedItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: rowIconName(for: item))
                    .foregroundColor(rowIconColor(for: item))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("L\(item.lineNumber)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15))
                            .cornerRadius(4)

                        if let task = item.draftTask {
                            Text(task.action.localizedTitle)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(badgeColor(for: task.action).opacity(0.15))
                                .foregroundColor(badgeColor(for: task.action))
                                .cornerRadius(4)

                            Text(task.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        } else {
                            Text(item.rawLine)
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if let task = item.draftTask {
                        Text(task.repeatDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        if task.action == .setLocation {
                            Text(task.coordinateText)
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(.secondary)
                        } else if task.action == .simulateRoute {
                            routeSummaryView(task: task, calculated: item.routeCalculated)
                        }
                    }
                }
            }

            ForEach(item.issues) { issue in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: issue.severity == .error ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundColor(issue.severity == .error ? .red : .orange)
                        .padding(.top, 1)
                    Text(issue.message)
                        .font(.caption)
                        .foregroundColor(issue.severity == .error ? .red : .orange)
                }
                .padding(.leading, 24)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func routeSummaryView(task: ScheduledLocation, calculated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(task.routeSummaryText)
                .font(.caption2)
                .foregroundColor(.secondary)
            if calculated {
                Text("\(task.resolvedTravelMode.localizedName) · \(task.formattedRouteDistance) · \(task.formattedRouteDuration)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func rowIconName(for item: BatchParsedItem) -> String {
        if item.hasErrors { return "xmark.circle.fill" }
        if item.hasWarnings { return "exclamationmark.triangle.fill" }
        return "checkmark.circle.fill"
    }

    private func rowIconColor(for item: BatchParsedItem) -> Color {
        if item.hasErrors { return .red }
        if item.hasWarnings { return .orange }
        return .green
    }

    private func badgeColor(for action: ScheduledAction) -> Color {
        switch action {
        case .setLocation: return .blue
        case .simulateRoute: return .green
        case .stopSimulation: return .red
        }
    }

    // MARK: - Actions

    private func replaceInputText(_ newText: String) {
        if inputText != newText {
            inputText = newText
        }
    }

    private func markDirtyAndCancel() {
        routeCalculator.cancel()
        isValidating = false
        routeProgressText = ""
        if validationResult != nil {
            isTextDirty = true
        }
    }

    private func runValidation() {
        routeCalculator.cancel()
        favorites = FavoritePlaceRecord.loadAll()

        let parsed = ScheduledBatchImporter.parse(
            text: inputText,
            favorites: favorites,
            defaultCRS: defaultCRS
        )

        let routeCount = parsed.filter { $0.needsRouteCalculation && !$0.hasBaseErrors }.count
        if routeCount == 0 {
            let checked = ScheduledBatchImporter.applyConflictChecks(
                to: parsed,
                existingTasks: existingTasks,
                mode: importMode
            )
            validationResult = BatchValidationResult(items: checked)
            isTextDirty = false
            isValidating = false
            routeProgressText = ""
            return
        }

        isValidating = true
        isTextDirty = false
        routeProgressText = String(format: String(localized: "Calculating route %lld/%lld…"), 1, routeCount)

        routeCalculator.calculateRoutes(
            for: parsed,
            onProgress: { current, total in
                routeProgressText = String(
                    format: String(localized: "Calculating route %lld/%lld…"),
                    current,
                    total
                )
            },
            completion: { itemsWithRoutes in
                let checked = ScheduledBatchImporter.applyConflictChecks(
                    to: itemsWithRoutes,
                    existingTasks: existingTasks,
                    mode: importMode
                )
                validationResult = BatchValidationResult(items: checked)
                isValidating = false
                routeProgressText = ""
            }
        )
    }

    private func recheckConflictsIfReady() {
        guard let current = validationResult, !isTextDirty, !isValidating else { return }
        let checked = ScheduledBatchImporter.applyConflictChecks(
            to: current.items,
            existingTasks: existingTasks,
            mode: importMode
        )
        validationResult = BatchValidationResult(items: checked)
    }

    private func handleImportTap() {
        guard canTriggerImport else { return }
        if importMode == .replace && hasRunningTask {
            let nameText = (runningTaskName?.isEmpty == false) ? runningTaskName! : String(localized: "Scheduled Route")
            UIApplication.shared.alert(
                title: String(localized: "Task Running"),
                body: String(
                    format: String(localized: "\"%@\" is currently running. Please manually stop it first before replacing existing tasks."),
                    nameText
                )
            )
            return
        }
        if importMode == .replace && !existingTasks.isEmpty {
            showReplaceConfirmAlert = true
        } else {
            commitImport()
        }
    }

    private func commitImport() {
        guard let result = validationResult, result.canImport else { return }
        let payload: [(task: ScheduledLocation, routeCoordinates: [CLLocationCoordinate2D]?)] = result.items.compactMap { item in
            guard let task = item.draftTask else { return nil }
            return (task: task, routeCoordinates: item.routeCoordinates)
        }
        onImport(payload, importMode == .replace)
        dismiss()
    }
}
