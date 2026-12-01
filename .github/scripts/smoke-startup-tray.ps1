param([Parameter(Mandatory)][string]$Executable)

$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'This probe is for a fresh GitHub-hosted Windows runner, not an installed desktop.'
}
$session = (Get-Process -Id $PID).SessionId
$explorer = Get-Process explorer -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session
if ($session -eq 0 -or !$explorer) {
    Write-Output '::warning::Tray GUI probe not run: no Explorer shell in the runner session.'
    '- Tray GUI probe: not run (no interactive Explorer shell).' >> $env:GITHUB_STEP_SUMMARY
    return
}
if ((Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).OpenUUYC -ne $null) {
    throw 'The tray-off fixture requires an absent OpenUUYC Run entry.'
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class OpenUUYCTrayProbe {
    private delegate bool Visit(IntPtr window, IntPtr data);
    [DllImport("user32.dll")]
    private static extern bool EnumWindows(Visit callback, IntPtr data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr GetProp(IntPtr window, string property);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindow(string className, string title);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern uint RegisterWindowMessage(string name);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern bool PostMessage(IntPtr window, uint message, IntPtr wparam, IntPtr lparam);
    public static IntPtr Center() {
        IntPtr result = IntPtr.Zero;
        EnumWindows((window, _) => {
            if (GetProp(window, "OpenUUYC.ControlCenter.Window.v1") == IntPtr.Zero) return true;
            result = window;
            return false;
        }, IntPtr.Zero);
        return result;
    }
    public static uint Owner(IntPtr window) {
        uint result;
        GetWindowThreadProcessId(window, out result);
        return result;
    }
    public static void End(IntPtr window) {
        PostMessage(window, RegisterWindowMessage("OpenUUYC.ControlCenter.ExitForUpdate.v1"), new IntPtr(1), IntPtr.Zero);
    }
}
'@
function Wait-Until([scriptblock]$Check, [string]$Failure) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        if (& $Check) { return }
        Start-Sleep -Milliseconds 150
    } while ($timer.Elapsed.TotalSeconds -lt 30)
    throw $Failure
}
function Tray-Window { [OpenUUYCTrayProbe]::FindWindow('OpenUUYC.Tray.v1', 'OpenUUYC Tray') }
if ([OpenUUYCTrayProbe]::Center() -ne [IntPtr]::Zero -or (Tray-Window) -ne [IntPtr]::Zero) {
    throw 'Unexpected pre-existing OpenUUYC GUI; refusing to reuse it.'
}

try {
    Start-Process -FilePath $Executable -ArgumentList @('gui','--background')
    Wait-Until { [OpenUUYCTrayProbe]::Center() -ne [IntPtr]::Zero } 'Background GUI did not register its control-center window.'
    $center = [OpenUUYCTrayProbe]::Center()
    $owner = [OpenUUYCTrayProbe]::Owner($center)
    Start-Sleep -Milliseconds 1200
    if ([OpenUUYCTrayProbe]::IsWindowVisible($center) -or (Tray-Window) -ne [IntPtr]::Zero) {
        throw 'Tray-off background launch opened a window or registered a tray icon.'
    }
    Write-Output 'Tray-off background launch: center registered, main window hidden, tray absent.'

    Start-Process -FilePath $Executable -ArgumentList 'gui'
    Wait-Until { [OpenUUYCTrayProbe]::IsWindowVisible($center) -and (Tray-Window) -ne [IntPtr]::Zero } 'Manual launch did not restore the existing control center and tray.'
    if ([OpenUUYCTrayProbe]::Owner((Tray-Window)) -ne $owner) { throw 'Tray does not belong to the original instance.' }
    if (![OpenUUYCTrayProbe]::PostMessage($center, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)) {
        throw 'Failed to close the control-center window.'
    }
    Wait-Until { ![OpenUUYCTrayProbe]::IsWindowVisible($center) -and (Tray-Window) -ne [IntPtr]::Zero } 'Closing the control-center window did not hide it while retaining the tray.'
    '- Tray GUI probe: background launch stays hidden with no tray; manual launch opens the same instance and restores tray; closing the window retains the tray.' >> $env:GITHUB_STEP_SUMMARY
    Write-Output 'Packaged application passed the tray-off and manual open/close smoke test.'
} finally {
    $active = [OpenUUYCTrayProbe]::Center()
    if ($active -ne [IntPtr]::Zero) { [OpenUUYCTrayProbe]::End($active) }
}
