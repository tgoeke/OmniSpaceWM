// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct LaunchPermissionsContent: View {
    let model: LaunchPermissionsModel

    var body: some View {
        VStack(spacing: 10) {
            ForEach(LaunchPermissionKind.allCases) { kind in
                LaunchPermissionRow(kind: kind, model: model)
            }
            OmniSpaceDataRow(open: model.openDataPage)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private struct LaunchPermissionRow: View {
    let kind: LaunchPermissionKind
    @Bindable var model: LaunchPermissionsModel

    private var granted: Bool {
        model.snapshot.isGranted(kind)
    }

    private var limited: Bool {
        kind == .accessibility && granted && model.snapshot.accessibilityLimited
    }

    private var title: String {
        kind.title(in: model.controlList)
    }

    private var status: String {
        if limited { return OmniSpacePermissionTexts.limitedStatus }
        return granted ? "Granted" : "Not Granted"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.systemImage)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                heading
                Text(kind.detail)
                    .fixedSize(horizontal: false, vertical: true)
                if kind == .accessibility { controlHelp }
                if !granted || limited { buttons }
            }
        }
        .font(.callout)
        .modifier(OmniSpacePermissionCard())
    }

    private var heading: some View {
        HStack(spacing: 7) {
            Text(title).font(.headline)
            Text(kind.isRequired ? "Required" : "Optional")
                .font(.caption.weight(.semibold))
                .foregroundStyle(kind.isRequired ? Color.orange : Color.secondary)
            Spacer(minLength: 12)
            Label(
                status,
                systemImage: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(granted ? Color.green : Color.orange)
        }
    }

    @ViewBuilder private var controlHelp: some View {
        if limited {
            Text(OmniSpacePermissionTexts.limitedHelp)
                .fixedSize(horizontal: false, vertical: true)
        } else if !granted {
            Text(OmniSpacePermissionTexts.addHelp(in: model.controlList))
                .fixedSize(horizontal: false, vertical: true)
            if model.controlList.offersChoiceOfApps {
                ForEach(OmniSpacePermissionTexts.choices) { choice in
                    Text("**\(choice.name):** \(choice.meaning)")
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 12)
                }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if kind == .screenRecording {
                Toggle("Don't ask about Screen Recording again", isOn: $model.screenRecordingDeclined)
                    .controlSize(.regular)
            }
            Spacer()
            if !granted {
                Button("Grant Access") { model.request(kind) }
                    .accessibilityLabel("Grant \(title) access")
            }
            Button("Open Settings") { model.openSettings(for: kind) }
                .accessibilityLabel("Open \(title) settings")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

private struct OmniSpaceDataRow: View {
    let open: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "network")
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(OmniSpacePermissionTexts.dataTitle).font(.headline)
                    Spacer(minLength: 12)
                    Button(OmniSpacePermissionTexts.dataLink, action: open)
                        .buttonStyle(.link)
                }
                Text(OmniSpacePermissionTexts.data)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .modifier(OmniSpacePermissionCard())
    }
}

private struct OmniSpacePermissionCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
    }
}
