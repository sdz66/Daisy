namespace Daisy.DesktopAgent;

internal sealed record RuntimeLayout(
    string RootDir,
    string PythonDir,
    string PythonBinDir,
    string ToolDir,
    string BinDir)
{
    public string DaisyExe => Path.Combine(BinDir, "daisy.exe");
    public string AppDir => Path.Combine(ToolDir, "daisy-ai");
    public string PythonExe => Path.Combine(AppDir, "Scripts", "python.exe");
    public string ApplicationMarker => Path.Combine(AppDir, "daisy-application");
    public bool IsComplete => File.Exists(DaisyExe) && File.Exists(PythonExe) && File.Exists(ApplicationMarker);

    public static RuntimeLayout Under(string rootDir) => new(
        rootDir,
        Path.Combine(rootDir, "python"),
        Path.Combine(rootDir, "python-bin"),
        Path.Combine(rootDir, "tools"),
        Path.Combine(rootDir, "bin"));
}

internal static class RuntimeEnvironment
{
    // Preserve the host's preview profile for beta recovery, not shell CLI settings.
    private static bool IsRuntimeOverride(string key) => key.ToUpperInvariant() switch
    {
        "DAISY_DESKTOP_DATA_DIR" or "DAISY_DESKTOP_AUTOSTART_VALUE" or "DAISY_DESKTOP_HOST"
            or "DAISY_DESKTOP_WEBUI_PORT" or "DAISY_DESKTOP_GATEWAY_PORT" => false,
        "VIRTUAL_ENV" or "CONDA_PREFIX" or "CONDA_DEFAULT_ENV" or "_DAISY_COMPLETE" => true,
        var name => name.StartsWith("DAISY_", StringComparison.Ordinal) || name.StartsWith("PYTHON", StringComparison.Ordinal)
            || name.StartsWith("UV_", StringComparison.Ordinal) || name.StartsWith("PIP_", StringComparison.Ordinal)
    };

    public static void ApplyTo(
        IDictionary<string, string?> environment,
        RuntimeLayout? runtimeLayout = null)
    {
        foreach (var key in environment.Keys.Where(IsRuntimeOverride).ToArray())
        {
            environment.Remove(key);
        }

        environment["PYTHONNOUSERSITE"] = "1";
        environment["PYTHONDONTWRITEBYTECODE"] = "1";
        environment["UV_NO_CONFIG"] = "1";
        environment["UV_MANAGED_PYTHON"] = "1";
        environment["UV_PYTHON_INSTALL_REGISTRY"] = "0";
        var layout = runtimeLayout ?? AppPaths.ActiveRuntimeLayout;
        environment["UV_PYTHON_INSTALL_DIR"] = layout.PythonDir;
        environment["UV_PYTHON_BIN_DIR"] = layout.PythonBinDir;
        var binDir = layout.BinDir;
#if DAISY_BETA
        if (runtimeLayout is null) binDir = Path.GetDirectoryName(AppPaths.DaisyExe)!;
#endif
        environment["UV_TOOL_DIR"] = layout.ToolDir;
        environment["UV_TOOL_BIN_DIR"] = binDir;
        environment["UV_CACHE_DIR"] = AppPaths.CacheDir;

        environment.TryGetValue("PATH", out var originalPath);
        var privatePath = string.Join(Path.PathSeparator, binDir, AppPaths.UvDir, layout.PythonBinDir);
        environment["PATH"] = string.IsNullOrWhiteSpace(originalPath)
            ? privatePath
            : privatePath + Path.PathSeparator + originalPath;
    }
}
