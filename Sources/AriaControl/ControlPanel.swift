import SwiftUI
import AriaCore

struct ControlPanel: View {
    @State private var snapshot: Snapshot?
    @State private var busy = false
    @State private var failure: String?
    @State private var needsPermission = false
    @State private var revision = 0
    @State private var saved = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "computermouse")
                    .font(.system(size: 31, weight: .light))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Aria II Pro").font(.title.bold())
                    Text(snapshot.map { $0.wired ? "USB cable" : "StrikeSpeed Pro receiver" } ?? "Fantech XD7V2P")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let s = snapshot, let percent = s.battery {
                    Label("\(percent)%", systemImage: s.charging ? "battery.100.bolt" : batteryIcon(percent))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Battery \(percent) percent\(s.charging ? ", charging" : "")")
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            Divider()
            if let s = snapshot {
                Editor(snapshot: s, busy: busy, saved: saved, refresh: { run() }, apply: { desired in
                    run(applying: desired, to: s)
                })
                .id(revision)
            } else {
                VStack(spacing: 14) {
                    if busy || failure == nil {
                        ProgressView()
                        Text("Reading mouse settings…")
                    } else {
                        Image(systemName: needsPermission ? "hand.raised" : "cable.connector").font(.largeTitle).foregroundStyle(.secondary)
                        Text(failure ?? "").multilineTextAlignment(.center).frame(maxWidth: 350)
                        if needsPermission {
                            Button("Open Input Monitoring") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                        Button("Refresh") { run() }.keyboardShortcut("r")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 480, idealWidth: 500, maxWidth: 680, minHeight: 590, idealHeight: 700)
        .onAppear { if snapshot == nil && !busy { run() } }
    }

    private func batteryIcon(_ percent: Int) -> String {
        let quartile = (percent + 12) / 25
        return "battery.\(min(quartile, 4) * 25)percent"
    }

    private func run(applying desired: MouseSettings? = nil, to original: Snapshot? = nil) {
        guard !busy else { return }
        busy = true
        saved = false
        Task { @MainActor in
            do {
                snapshot = try await Task.detached(priority: .userInitiated) {
                    if let desired, let original { return try Mouse.apply(desired, to: original) }
                    return try Mouse.read()
                }.value
                revision += 1
                failure = nil
                saved = desired != nil
            } catch {
                snapshot = nil
                failure = error.localizedDescription
                needsPermission = (error as? MouseError)?.needsInputMonitoring == true
            }
            busy = false
        }
    }
}

private struct Editor: View {
    let snapshot: Snapshot
    let busy: Bool
    let saved: Bool
    let refresh: () -> Void
    let apply: (MouseSettings) -> Void
    @State private var draft: MouseSettings
    @State private var fields: [String]

    init(snapshot: Snapshot, busy: Bool, saved: Bool, refresh: @escaping () -> Void, apply: @escaping (MouseSettings) -> Void) {
        self.snapshot = snapshot
        self.busy = busy
        self.saved = saved
        self.refresh = refresh
        self.apply = apply
        _draft = State(initialValue: snapshot.settings)
        _fields = State(initialValue: snapshot.settings.dpi.map(String.init))
    }

    private var edited: MouseSettings? {
        var result = draft
        for index in 0..<draft.stageCount {
            guard let value = Int(fields[index]), (50...26000).contains(value), value.isMultiple(of: 50) else { return nil }
            result.dpi[index] = value
        }
        return result
    }

    private var dirty: Bool { edited != snapshot.settings }

    var body: some View {
        Form {
            Section("Sensitivity") {
                Picker("Enabled DPI stages", selection: $draft.stageCount) {
                    ForEach(1...4, id: \.self) { Text(String($0)).tag($0) }
                }
                .pickerStyle(.segmented).frame(maxWidth: .infinity)
                .onChange(of: draft.stageCount) { count in
                    draft.activeStage = min(draft.activeStage, count - 1)
                }
                ForEach(0..<draft.stageCount, id: \.self) { stage in
                    HStack(spacing: 8) {
                        Button {
                            draft.activeStage = stage
                        } label: {
                            Label("Stage \(stage + 1)", systemImage: draft.activeStage == stage ? "largecircle.fill.circle" : "circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(draft.activeStage == stage ? Color.accentColor : Color.primary)
                        .accessibilityLabel("Activate stage \(stage + 1)")
                        .accessibilityAddTraits(draft.activeStage == stage ? .isSelected : [])
                        Spacer()
                        TextField("DPI", text: $fields[stage])
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                            .monospacedDigit().frame(width: 82)
                            .accessibilityLabel("Stage \(stage + 1) sensitivity in DPI")
                        Text("DPI").foregroundStyle(.secondary)
                    }
                }
                if edited == nil {
                    Text("Enter 50–26,000 DPI in steps of 50.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Performance") {
                Picker("Polling rate", selection: $draft.pollingRate) {
                    ForEach(MouseSettings.rates.filter { $0 <= snapshot.maxRate }, id: \.self) { Text("\(String($0)) Hz").tag($0) }
                }
                Picker("Lift-off distance", selection: $draft.liftOff) {
                    Text("1 mm").tag(1)
                    Text("2 mm").tag(2)
                }
                Picker("Click debounce", selection: $draft.debounce) {
                    ForEach(0...20, id: \.self) { Text("\($0) ms").tag($0) }
                }
            }
            Section("Tracking") {
                Toggle("Motion Sync", isOn: $draft.motionSync)
                Toggle("Angle snapping", isOn: $draft.angleSnapping)
                Toggle("Ripple control", isOn: $draft.rippleControl)
            }.toggleStyle(.switch)
        }
        .formStyle(.grouped)
        .disabled(busy)
        Divider()
        HStack(spacing: 9) {
            if busy {
                ProgressView().controlSize(.small)
            } else if saved && !dirty {
                Label("Saved to mouse", systemImage: "checkmark").foregroundStyle(.secondary)
            } else {
                Text("Profile \(snapshot.profile + 1)").foregroundStyle(.secondary)
            }
            Spacer()
            if dirty {
                Button("Revert") {
                    draft = snapshot.settings
                    fields = draft.dpi.map(String.init)
                }
            } else {
                Button("Refresh", action: refresh).keyboardShortcut("r")
            }
            Button("Apply") { if let edited { apply(edited) } }
                .keyboardShortcut(.defaultAction)
                .disabled(!dirty || edited == nil)
        }
        .disabled(busy)
        .padding(.horizontal, 22).padding(.vertical, 13)
    }
}
