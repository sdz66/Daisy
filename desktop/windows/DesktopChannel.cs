namespace Daisy.DesktopAgent;

internal static class DesktopChannel
{
#if DAISY_BETA
    internal const string Profile = "DaisyBeta", DisplayName = "daisy (beta)", InstanceName = "DaisyDesktopAgent.Beta";
    internal const int WebUiPort = 8767, GatewayPort = 18792;
#else
    internal const string Profile = "Daisy", DisplayName = "Daisy", InstanceName = "DaisyDesktopAgent";
    internal const int WebUiPort = 8765, GatewayPort = 18790;
#endif
}
