import PackagePlugin

/// Gives gather-windows its version, and the commit for its logs, before every build.
@main struct SourceVersion: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) -> [Command] {
        let folder = context.pluginWorkDirectoryURL
        return [
            .prebuildCommand(
                displayName: "Read the version and the commit",
                executable: context.package.directoryURL.appending(path: "Scripts/source-version.sh"),
                arguments: [folder.appending(path: "SourceVersion.swift").path(percentEncoded: false)],
                outputFilesDirectory: folder)
        ]
    }
}
