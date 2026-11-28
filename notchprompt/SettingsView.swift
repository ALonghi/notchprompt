//
//  SettingsView.swift
//  notchprompt
//
//  Created by Saif on 2026-02-08.
//

import SwiftUI
import AppKit
import CoreGraphics

struct SettingsView: View {
    @ObservedObject private var model = PrompterModel.shared
    @ObservedObject private var catalog = DisplayCatalog.shared

    var body: some View {
        Form {
            displaySection
            playbackSection
            appearanceSection
            shortcutsSection
        }
        .formStyle(.grouped)
    }

    // MARK: - Display

    private var displaySection: some View {
        let state = catalog.selectionState(
            selectedID: model.selectedScreenID,
            selectedName: model.selectedScreenName
        )

        return Section {
            DisplayArrangementView(
                displays: catalog.displays,
                overlayDisplayID: state.overlayDisplay?.id,
                overlaySize: CGSize(width: model.overlayWidth, height: model.overlayHeight)
            ) { display in
                model.selectDisplay(id: display.id, name: display.name)
            }
            .frame(height: 136)

            Picker("Show on", selection: displayPickerSelection(for: state)) {
                Text(catalog.automaticTitle).tag(CGDirectDisplayID(0))
                Divider()
                ForEach(catalog.displays) { display in
                    Text(display.name).tag(display.id)
                }
                if case .disconnected(let name, _) = state {
                    Text("\(name.isEmpty ? "Saved display" : name) (not connected)")
                        .tag(model.selectedScreenID)
                }
            }

            Toggle("Show overlay", isOn: $model.isOverlayVisible)

            Toggle(isOn: $model.privacyModeEnabled) {
                Text("Privacy mode")
                Text("Hide the overlay from screen sharing and recordings. Best effort: some apps may still capture it.")
            }
        } header: {
            Text("Display")
        } footer: {
            Text("Click a display to move the teleprompter there, or drag the overlay onto another screen.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func displayPickerSelection(for state: DisplaySelectionState) -> Binding<CGDirectDisplayID> {
        Binding(
            get: {
                switch state {
                case .automatic:
                    return 0
                case .display(let display):
                    return display.id
                case .disconnected:
                    return model.selectedScreenID
                }
            },
            set: { id in
                if id == 0 {
                    model.selectDisplay(id: 0, name: "")
                } else if let display = catalog.display(withID: id) {
                    model.selectDisplay(id: display.id, name: display.name)
                }
            }
        )
    }

    // MARK: - Playback

    private var playbackSection: some View {
        Section("Playback") {
            LabeledContent("Speed") {
                slider(
                    $model.speedPointsPerSecond,
                    in: PrompterModel.speedRange,
                    step: PrompterModel.speedStep,
                    label: "Speed"
                )
            }

            Picker("When the script ends", selection: Binding(
                get: { model.scrollMode },
                set: { model.setScrollMode($0) }
            )) {
                Text("Loop").tag(PrompterModel.ScrollMode.infinite)
                Text("Stop").tag(PrompterModel.ScrollMode.stopAtEnd)
            }
            .pickerStyle(.segmented)

            Picker("Countdown", selection: $model.countdownBehavior) {
                ForEach(PrompterModel.CountdownBehavior.allCases, id: \.self) { behavior in
                    Text(behavior.label).tag(behavior)
                }
            }

            LabeledContent("Countdown length") {
                HStack(spacing: 4) {
                    NumericValueField(
                        value: Binding(
                            get: { Double(model.countdownSeconds) },
                            set: { model.countdownSeconds = Int($0) }
                        ),
                        range: 0...10,
                        step: 1,
                        label: "Countdown length",
                        width: 36
                    )
                    Text("s")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Stepper("Countdown length", value: $model.countdownSeconds, in: 0...10)
                        .labelsHidden()
                }
            }
            .disabled(model.countdownBehavior == .never)
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            LabeledContent("Text size") {
                slider($model.fontSize, in: 12...40, step: 1, label: "Text size")
            }
            LabeledContent("Overlay width") {
                slider($model.overlayWidth, in: 400...1200, step: 10, label: "Overlay width")
            }
            LabeledContent("Overlay height") {
                slider($model.overlayHeight, in: 120...300, step: 2, label: "Overlay height")
            }
        }
    }

    // MARK: - Shortcuts

    private var shortcutsSection: some View {
        Section("Keyboard Shortcuts") {
            ForEach(ShortcutCommand.allCases, id: \.self) { command in
                LabeledContent(command.title) {
                    Text(command.displayShortcut)
                        .monospaced()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func slider(
        _ value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double,
        label: String
    ) -> some View {
        HStack(spacing: 8) {
            // Rounded here rather than with `step:`, which draws a tick mark per step.
            Slider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { value.wrappedValue = (($0 / step).rounded() * step) }
                ),
                in: range
            )
            .labelsHidden()
            NumericValueField(value: value, range: range, step: step, label: label)
        }
    }
}

/// A small typeable number next to a slider or stepper. Shows the live value while
/// not being edited; commits on Return or when focus leaves, clamped to `range` and
/// rounded to `step`. Input that isn't a number reverts to the current value.
private struct NumericValueField: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String
    var width: CGFloat = 48

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $draft)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .foregroundStyle(isFocused ? .primary : .secondary)
            .frame(width: width)
            .focused($isFocused)
            .onSubmit(commit)
            .onAppear { draft = formatted(value) }
            .onChange(of: value) { _, newValue in
                // While typing, the draft wins; otherwise mirror the slider/stepper live.
                if !isFocused { draft = formatted(newValue) }
            }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    draft = formatted(value)
                } else {
                    commit()
                }
            }
            .accessibilityLabel(label)
    }

    private func commit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let typed = Double(text), typed.isFinite {
            let rounded = (typed / step).rounded() * step
            let clamped = min(max(rounded, range.lowerBound), range.upperBound)
            if clamped != value { value = clamped }
        }
        // Always reformat: covers invalid input and values that clamp/round back to the current one.
        draft = formatted(value)
    }

    private func formatted(_ number: Double) -> String {
        String(Int(number.rounded()))
    }
}

#if DEBUG
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .frame(width: 360, height: 640)
    }
}
#endif
