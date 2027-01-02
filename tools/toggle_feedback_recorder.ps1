# VicePlus Feedback Toggle Recorder
# 1st launch: starts GPU-accelerated (ddagrab + h264_nvenc) screen + active microphone recording to A:\Games\VicePlus\recordings\
# 2nd launch: gracefully sends 'q' to ffmpeg stdin so the MP4 finalizes cleanly, plays confirmation chime, and shows tray toast.
param(
    [switch]$Worker,
    [string]$OutFile = "",
    [string]$MicName = ""
)

$ErrorActionPreference = "Stop"

$RecordingsDir = "A:\Games\VicePlus\recordings"
$StateDir      = Join-Path $env:LOCALAPPDATA "VicePlus"
$StateFile     = Join-Path $StateDir "recorder_state.json"
$StopFlag      = Join-Path $StateDir "recorder.stop"
$LogFile       = Join-Path $StateDir "recorder.log"
$FfmpegExe     = (Get-Command ffmpeg -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1)
if (-not $FfmpegExe) { $FfmpegExe = "C:\ProgramData\chocolatey\bin\ffmpeg.exe" }

New-Item -ItemType Directory -Force -Path $RecordingsDir | Out-Null
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null

function Show-TrayToast([string]$Title, [string]$Body, [bool]$IsError = $false) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $ni = New-Object System.Windows.Forms.NotifyIcon
        $ni.Icon = if ($IsError) { [System.Drawing.SystemIcons]::Error } else { [System.Drawing.SystemIcons]::Information }
        $ni.BalloonTipIcon = if ($IsError) { [System.Windows.Forms.ToolTipIcon]::Error } else { [System.Windows.Forms.ToolTipIcon]::Info }
        $ni.BalloonTipTitle = $Title
        $ni.BalloonTipText  = $Body
        $ni.Visible = $true
        $ni.ShowBalloonTip(4000)
        Start-Sleep -Milliseconds 1800
        $ni.Visible = $false
        $ni.Dispose()
    } catch {}
}

function Play-Chime([bool]$Starting) {
    try {
        if ($Starting) {
            [console]::Beep(587, 110)
            [console]::Beep(880, 160)
        } else {
            [console]::Beep(880, 110)
            [console]::Beep(523, 190)
        }
    } catch {}
}

function Get-DefaultMicName {
    try {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
    int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
    int OpenPropertyStore(int stgmAccess, out IPropertyStore ppProperties);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
    int GetState(out int pdwState);
}
[Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore {
    int GetCount(out int cProps);
    int GetAt(int iProp, out PROPERTYKEY pkey);
    int GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
}
[StructLayout(LayoutKind.Sequential)] struct PROPERTYKEY { public Guid fmtid; public int pid; }
[StructLayout(LayoutKind.Explicit)] struct PROPVARIANT { [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr p; }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
    int EnumAudioEndpoints(int dataFlow, int dwStateMask, out IntPtr ppDevices);
    int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppEndpoint);
}
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator {}
public class VicePlusMicProbe {
    public static string GetDefaultMic() {
        var en = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
        IMMDevice dev;
        if (en.GetDefaultAudioEndpoint(1, 0, out dev) != 0) return "";
        IPropertyStore ps;
        dev.OpenPropertyStore(0, out ps);
        var pk = new PROPERTYKEY { fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 };
        PROPVARIANT pv;
        ps.GetValue(ref pk, out pv);
        return pv.p != IntPtr.Zero ? Marshal.PtrToStringUni(pv.p) : "";
    }
}
"@ -ErrorAction SilentlyContinue
        $mic = [VicePlusMicProbe]::GetDefaultMic()
        if (-not [string]::IsNullOrWhiteSpace($mic)) { return $mic.Trim() }
    } catch {}
    return "Headset Voice (JBL Quantum 600 Chat)"
}

if ($Worker) {
    if (Test-Path $StopFlag) { Remove-Item -Force $StopFlag -ErrorAction SilentlyContinue }
    if ([string]::IsNullOrWhiteSpace($MicName)) { $MicName = Get-DefaultMicName }

    $argsList = @(
        "-y", "-hide_banner", "-loglevel", "warning",
        "-init_hw_device", "d3d11va",
        "-filter_complex", "ddagrab=framerate=30:draw_mouse=1,hwdownload,format=bgra,format=nv12[v]"
    )
    $useAudio = -not [string]::IsNullOrWhiteSpace($MicName)
    if ($useAudio) {
        $argsList += @("-thread_queue_size", "1024", "-f", "dshow", "-i", "audio=$MicName")
    }
    $argsList += @("-map", "[v]")
    if ($useAudio) {
        $argsList += @("-map", "0:a", "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2")
    }
    $argsList += @(
        "-c:v", "h264_nvenc", "-preset", "p4", "-tune", "hq",
        "-rc", "vbr", "-cq", "23", "-b:v", "0", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        $OutFile
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FfmpegExe
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    foreach ($a in $argsList) { [void]$psi.ArgumentList.Add($a) }

    $proc = [System.Diagnostics.Process]::Start($psi)
    $stateObj = @{
        worker_pid = $PID
        ffmpeg_pid = $proc.Id
        output     = $OutFile
        mic        = $MicName
        started_at = (Get-Date).ToString("o")
    }
    $stateObj | ConvertTo-Json | Set-Content -LiteralPath $StateFile -Encoding UTF8

    $errTask = $proc.StandardError.ReadToEndAsync()
    while (-not $proc.HasExited) {
        if (Test-Path $StopFlag) {
            try {
                $proc.StandardInput.WriteLine("q")
                $proc.StandardInput.Flush()
            } catch {}
            if (-not $proc.WaitForExit(10000)) {
                try { $proc.Kill() } catch {}
            }
            break
        }
        Start-Sleep -Milliseconds 150
    }
    $errText = ""
    try { $errText = $errTask.GetAwaiter().GetResult() } catch {}
    if ($errText) {
        Set-Content -LiteralPath $LogFile -Value $errText -Encoding UTF8
    }
    Remove-Item -Force $StopFlag -ErrorAction SilentlyContinue
    Remove-Item -Force $StateFile -ErrorAction SilentlyContinue
    exit 0
}

# --- TOGGLE ENTRYPOINT ---
if (Test-Path $StateFile) {
    $st = $null
    try { $st = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json } catch {}
    $alive = $false
    if ($st -and $st.ffmpeg_pid) {
        $p = Get-Process -Id ([int]$st.ffmpeg_pid) -ErrorAction SilentlyContinue
        if ($p -and -not $p.HasExited) { $alive = $true }
    }
    if ($alive) {
        # STOP active recording gracefully
        New-Item -ItemType File -Force -Path $StopFlag | Out-Null
        $deadline = (Get-Date).AddSeconds(12)
        while ((Get-Date) -lt $deadline) {
            $p = Get-Process -Id ([int]$st.ffmpeg_pid) -ErrorAction SilentlyContinue
            if (-not $p -or $p.HasExited) { break }
            Start-Sleep -Milliseconds 150
        }
        Start-Sleep -Milliseconds 400
        Play-Chime $false
        $savedPath = $st.output
        $sizeMb = if (Test-Path $savedPath) { [math]::Round((Get-Item $savedPath).Length / 1MB, 1) } else { 0 }
        $fname = Split-Path -Leaf $savedPath
        Show-TrayToast "VicePlus Recorder — SAVED" "Stopped & saved $fname ($sizeMb MB) in A:\Games\VicePlus\recordings\"
        exit 0
    } else {
        # Stale state file cleanup
        Remove-Item -Force $StateFile -ErrorAction SilentlyContinue
        Remove-Item -Force $StopFlag -ErrorAction SilentlyContinue
    }
}

# START new recording
if (-not (Test-Path $FfmpegExe)) {
    Show-TrayToast "VicePlus Recorder — Error" "ffmpeg.exe was not found." $true
    exit 1
}
$stamp   = Get-Date -Format "yyyyMMdd_HHmmss"
$outPath = Join-Path $RecordingsDir "viceplus_feedback_$stamp.mp4"
$mic     = Get-DefaultMicName

$pwshExe = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1)
if (-not $pwshExe) { $pwshExe = "powershell.exe" }

$argStr = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Worker -OutFile `"$outPath`""
Start-Process -FilePath $pwshExe -WindowStyle Hidden -ArgumentList $argStr

# Wait up to 4 seconds for ffmpeg to come up cleanly
$started = $false
for ($i = 0; $i -lt 25; $i++) {
    Start-Sleep -Milliseconds 160
    if (Test-Path $StateFile) {
        try {
            $st = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
            if ($st.ffmpeg_pid -and (Get-Process -Id ([int]$st.ffmpeg_pid) -ErrorAction SilentlyContinue)) {
                $started = $true
                break
            }
        } catch {}
    }
}

if ($started) {
    Play-Chime $true
    $fname = Split-Path -Leaf $outPath
    Show-TrayToast "VicePlus Recorder — RECORDING" "Recording screen + mic ($mic) to $fname. Click shortcut again (or Ctrl+Alt+R) to stop."
} else {
    Play-Chime $false
    Show-TrayToast "VicePlus Recorder — Failed" "Could not start recording. Check %LOCALAPPDATA%\VicePlus\recorder.log" $true
    exit 1
}
