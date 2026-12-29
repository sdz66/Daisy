import Foundation

final class RuntimeManager: Sendable {
    private let runner = ProcessRunner()

    func localMain(_ action: String = "update", expected: String? = nil) async throws -> String {
        guard AppPaths.isBeta, let host = Bundle.main.executableURL else {
            throw DesktopError.runtime("Local main builds are available only in daisy (beta).")
        }
        if action != "status" { try AppPaths.ensureDirectories() }
        let tools = AppPaths.resources.appendingPathComponent("main-update")
        let result = try await runner.run(RuntimeLayout(root: AppPaths.resources).pythonExecutable,
            arguments: ["-I", "-B", tools.appendingPathComponent("beta_update.py").path, action,
                        "--root", AppPaths.mainUpdates.path, "--manifest", AppPaths.releaseManifest.path,
                        "--constraints", tools.appendingPathComponent("constraints.txt").path, "--host", host.path]
                        + (expected.map { ["--expected", $0] } ?? []),
            label: "Local beta update")
        guard result.succeeded else { throw DesktopError.process(result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    func bootstrap(force: Bool = false, progress: (@Sendable (String) -> Void)? = nil) async throws -> RuntimeLayout {
        try AppPaths.ensureDirectories()
        _ = try ReleaseManifest.load()
        let layout = try bundledLayout()
        try validateStructure(layout)

        if force {
            progress?("Verifying Daisy installation...")
            try await verifyCommands(layout)
        }

        try await ConfigManager(runner: runner).ensureConfig(daisy: layout.daisy)
        if force { progress?("daisy installation verified.") }
        return layout
    }

    private func bundledLayout() throws -> RuntimeLayout {
        guard let layout = AppPaths.activeLayout() else {
            throw DesktopError.runtime("The bundled Daisy runtime is missing from the application.")
        }
        return layout
    }

    private func validateStructure(_ layout: RuntimeLayout) throws {
        for executable in [layout.pythonExecutable, layout.daisy] {
            guard FileManager.default.isExecutableFile(atPath: executable.path) else {
                throw DesktopError.runtime(
                    "The bundled Daisy runtime is incomplete: \(executable.lastPathComponent) is missing."
                )
            }
        }
    }

    private func verifyCommands(_ layout: RuntimeLayout) async throws {
        let environment = RuntimeEnvironment.make(for: layout)
        for (arguments, label) in [
            (["--version"], "daisy --version"),
            (["gateway", "--help"], "daisy gateway --help"),
            (["webui", "--help"], "daisy webui --help"),
        ] {
            let result = try await runner.run(
                layout.daisy,
                arguments: arguments,
                label: label,
                environment: environment
            )
            guard result.succeeded else {
                throw DesktopError.process(
                    "\(label) failed with exit code \(result.exitCode).\n\(result.standardError)"
                )
            }
        }
    }
}
