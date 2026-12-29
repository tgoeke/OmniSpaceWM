// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum OmniSpacePermissionTexts {
    struct Choice: Equatable, Identifiable {
        let name: String
        let meaning: String

        var id: String {
            name
        }
    }

    static let introduction = "OmniSpaceWM needs the first two permissions to start. The third is optional."
    static let limitedStatus = "Some Apps"

    static let choices = [
        Choice(
            name: "Choose Apps",
            meaning: "OmniSpaceWM controls only the apps that you add and set to “Always”. It does not arrange the windows of other apps. Each new app must be added."
        ),
        Choice(
            name: "Override System Protections",
            meaning: "OmniSpaceWM controls all apps, including new ones, and gets the full access described above."
        )
    ]

    static let limitedHelp = "OmniSpaceWM controls only the apps that you chose. To add more, click “Open Settings”, then “ⓘ” beside OmniSpaceWM. Add each app and set it to “Always”."

    static let dataTitle = "Data"
    static let data = "When it starts, usually at most once a day, OmniSpaceWM asks GitHub for updates to the app, OmniWM's community catalog and the styles that you installed. GitHub receives your IP address, your language, the versions of OmniSpaceWM and macOS, and the names of the GitHub projects that your styles come from."
    static let dataLink = "What Leaves Your Mac"
    static let dataPage =
        URL(string: "https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/permissions-and-data.md")!

    static func addHelp(in list: OmniSpaceControlList) -> String {
        list.offersChoiceOfApps
            ? "If OmniSpaceWM is not in the list, click “+” to add it. macOS offers two options:"
            : "If OmniSpaceWM is not in the list, click “+” to add it. The permission covers all apps."
    }

    static var missingTitle: String {
        "Permission required: \(OmniSpaceControlList.current.name)"
    }

    static let missingMessage = "OmniSpaceWM needs this permission to find and arrange windows."

    static var missingRemediation: String {
        "Open System Settings → Privacy & Security → \(OmniSpaceControlList.current.name) and turn on OmniSpaceWM. If it is not in the list, click “+” to add it."
    }

    static let limitedTitle = "Some apps are not arranged"

    static func limitedMessage(_ apps: [String]) -> String {
        "OmniSpaceWM has no permission to control \(apps.formatted(.list(type: .or).locale(Locale(identifier: "en_US"))))."
    }

    static var limitedRemediation: String {
        "To add an app, open System Settings → Privacy & Security → \(OmniSpaceControlList.current.name) and click “ⓘ” beside OmniSpaceWM. Add the app and set it to “Always”, then quit and reopen that app."
    }
}
