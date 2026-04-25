import SwiftUI
import AppKit

struct DrawwerSettingsView: View {
    @EnvironmentObject var coordinator: AppCoordinator
    @Environment(ConfigService.self) private var configService

    @AppStorage("dw.colorScheme")      private var colorScheme      = "system"
    @AppStorage("dw.showOnAllSpaces")  private var showOnAllSpaces  = true

    @State private var pinnedService = PinnedDestinationService.shared

    var body: some View {
        @Bindable var svc = configService
        ScrollView {
            Form {
                // MARK: File Operations
                Section {
                    Picker("Default operation", selection: $svc.config.defaultOp) {
                        Text("Move").tag(Operation.move)
                        Text("Copy").tag(Operation.copy)
                    }
                    .pickerStyle(.segmented)

                    Picker("On conflict", selection: $svc.config.conflict) {
                        Text("Ask").tag(ConflictPolicy.ask)
                        Text("Replace").tag(ConflictPolicy.replace)
                        Text("Keep both").tag(ConflictPolicy.keepBoth)
                    }

                    Toggle("Auto-clear after delivery", isOn: $svc.config.autoClear)

                    Stepper(
                        "History limit: \(svc.config.historyLimit)",
                        value: $svc.config.historyLimit,
                        in: 100...2000,
                        step: 100
                    )
                } header: {
                    Text("File Operations")
                } footer: {
                    Text("\"Auto-clear\" removes the tile after a successful move or copy.")
                        .foregroundStyle(.secondary)
                }

                // MARK: Pinned Destinations
                Section {
                    ForEach(pinnedService.destinations) { dest in
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dest.name).font(.body)
                                Text(dest.path)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                pinnedService.remove(dest)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if pinnedService.destinations.count < PinnedDestinationService.maxPins {
                        Button {
                            pickPinnedDestination()
                        } label: {
                            Label("Add Destination…", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    Text("Pinned Destinations")
                } footer: {
                    Text("Right-click a file tile to send it directly to a pinned folder. Up to \(PinnedDestinationService.maxPins) destinations.")
                        .foregroundStyle(.secondary)
                }

                // MARK: Window Behaviour
                Section {
                    Toggle("Show on all Spaces", isOn: $showOnAllSpaces)
                        .onChange(of: showOnAllSpaces) { _, new in
                            coordinator.applySpacesBehavior(showOnAllSpaces: new)
                        }
                } header: {
                    Text("Window")
                }

                // MARK: Appearance
                Section {
                    Picker("Appearance", selection: $colorScheme) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: colorScheme) { _, new in
                        coordinator.applyAppearance(scheme: new)
                    }
                } header: {
                    Text("Appearance")
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 400, height: 520)
        .onChange(of: configService.config) { configService.save() }
        .onAppear {
            coordinator.applyAppearance(scheme: colorScheme)
            coordinator.applySpacesBehavior(showOnAllSpaces: showOnAllSpaces)
        }
    }

    private func pickPinnedDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Pin Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pinnedService.add(name: url.lastPathComponent, url: url)
    }
}
