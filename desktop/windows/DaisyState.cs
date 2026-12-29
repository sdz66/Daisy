using System.Text.Json;

namespace Daisy.DesktopAgent;

internal sealed class DaisyState
{
    public bool GatewayWasRunning { get; set; }
    public DateTimeOffset? LastSuccessfulStart { get; set; }
    public string? LastError { get; set; }
    public bool WindowCloseTipShown { get; set; }

    public static DaisyState Load()
    {
        try
        {
            if (!File.Exists(AppPaths.StatePath))
            {
                return new DaisyState();
            }

            var json = File.ReadAllText(AppPaths.StatePath);
            return JsonSerializer.Deserialize<DaisyState>(json) ?? new DaisyState();
        }
        catch (Exception ex)
        {
            AppLog.Error("Failed to read desktop state.", ex);
            return new DaisyState();
        }
    }

    public void Save()
    {
        try
        {
            SaveOrThrow();
        }
        catch (Exception ex)
        {
            AppLog.Error("Failed to write desktop state.", ex);
        }
    }

    public void SaveOrThrow()
    {
        AppPaths.EnsureRuntimeDirectories();
        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
        AtomicFile.WriteAllText(AppPaths.StatePath, json + Environment.NewLine);
    }
}
