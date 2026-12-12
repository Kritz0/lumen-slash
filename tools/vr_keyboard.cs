// Asks SteamVR for its keyboard (the game itself uses OpenXR, which cannot) and hands the text back.
// Usage: vr_keyboard.exe <result file> <game process id> <12 numbers: where the keyboard stands> <existing text, base64>
// Result file: line 1 = open | done | closed | error: <why>, line 2 = the text, base64.
// Build: C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /platform:x64 /target:winexe /out:vr_keyboard.exe vr_keyboard.cs
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

// The keyboard without a text box of its own sends single keys; the text is put together here.
public sealed class TypedText
{
    public string Text;
    public bool Entered;

    public TypedText(string existing) { Text = existing; }

    public void Keys(string keys)
    {
        if (keys.Length == 0 || keys[0] == '\x1b') return;  // arrow keys
        foreach (char c in keys)
        {
            if (c == '\b') { if (Text.Length > 0) Text = Text.Substring(0, Text.Length - 1); }
            else if (c == '\n' || c == '\r') Entered = true;
            else if (c >= ' ' && Text.Length < 128) Text += c;
        }
    }

    // the up to 8 characters of a key event; they follow the event header (16 bytes, 12 if packed)
    public static string FromEvent(byte[] ev)
    {
        int start = ev[16] != 0 ? 16 : 12;
        int length = 0;
        while (length < 8 && ev[start + length] != 0) length++;
        return Encoding.UTF8.GetString(ev, start, length);
    }
}

static class VrKeyboard
{
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr LoadLibraryW(string path);

    [DllImport("openvr_api", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr VR_InitInternal(out int error, int applicationType);
    [DllImport("openvr_api", CallingConvention = CallingConvention.Cdecl)]
    static extern void VR_ShutdownInternal();
    [DllImport("openvr_api", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr VR_GetGenericInterface(string version, out int error);

    // entries of the IVROverlay_029 function table (openvr_capi.h)
    const int CreateOverlayAt = 1, DestroyOverlayAt = 3, PollEventAt = 49, ShowForOverlayAt = 77, GetTextAt = 78, HideAt = 79, PlaceAt = 80;

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int CreateOverlay(byte[] key, byte[] name, out ulong handle);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int DestroyOverlay(ulong handle);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    [return: MarshalAs(UnmanagedType.I1)]
    delegate bool PollEvent(ulong handle, byte[] ev, uint size);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int ShowForOverlay(ulong handle, int inputMode, int lineMode, uint flags, byte[] description, uint maxChars, byte[] existing, ulong userValue);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate uint GetText(byte[] text, uint size);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate void Hide();
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate void Place(int trackingSpace, float[] matrix34);

    static float[] place;

    const int ApplicationOverlay = 2, ApplicationBackground = 3;
    const int KeyboardClosed = 1200, KeyboardCharInput = 1201, KeyboardDone = 1202;

    static string resultPath;

    static void Report(string status, string text)
    {
        for (int attempt = 0; attempt < 10; attempt++)
        {
            try
            {
                File.WriteAllText(resultPath, status + "\n" + Convert.ToBase64String(Encoding.UTF8.GetBytes(text)));
                File.AppendAllText(resultPath + ".log", DateTime.Now.ToString("s") + " " + status + "\r\n");
                return;
            }
            catch (IOException) { Thread.Sleep(20); }
        }
    }

    static void Log(string line)
    {
        try { File.AppendAllText(resultPath + ".log", DateTime.Now.ToString("s") + " " + line + "\r\n"); }
        catch (IOException) { }
    }

    static byte[] Utf8(string s) { return Encoding.UTF8.GetBytes(s + "\0"); }

    static T Entry<T>(IntPtr table, int index)
    {
        IntPtr fn = Marshal.ReadIntPtr(table, index * IntPtr.Size);
        return (T)(object)Marshal.GetDelegateForFunctionPointer(fn, typeof(T));
    }

    // SteamVR notes where it is installed in openvrpaths.vrpath
    static string FindDll()
    {
        string paths = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"openvr\openvrpaths.vrpath");
        if (File.Exists(paths))
        {
            Match runtime = Regex.Match(File.ReadAllText(paths), "\"runtime\"\\s*:\\s*\\[\\s*\"((?:[^\"\\\\]|\\\\.)*)\"");
            if (runtime.Success)
            {
                string dll = Path.Combine(runtime.Groups[1].Value.Replace("\\\\", "\\"), @"bin\win64\openvr_api.dll");
                if (File.Exists(dll)) return dll;
            }
        }
        string fallback = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Steam\steamapps\common\SteamVR\bin\win64\openvr_api.dll");
        return File.Exists(fallback) ? fallback : null;
    }

    static int Main(string[] args)
    {
        if (args.Length < 2) return 2;
        resultPath = args[0];
        bool probe = args[1] == "probe";  // only look whether SteamVR answers, show nothing
        int parent = 0;
        if (!probe) int.TryParse(args[1], out parent);
        string existing = args.Length > 3 ? Encoding.UTF8.GetString(Convert.FromBase64String(args[3])) : "";
        if (args.Length > 2)
        {
            string[] numbers = args[2].Split(',');
            if (numbers.Length == 12) place = Array.ConvertAll(numbers, n => float.Parse(n, System.Globalization.CultureInfo.InvariantCulture));
        }
        try
        {
            string dll = FindDll();
            if (dll == null || LoadLibraryW(dll) == IntPtr.Zero) { Report("error: openvr_api.dll not found", ""); return 1; }
            int error;
            // the probe joins only a SteamVR that is already running, it never starts one
            VR_InitInternal(out error, probe ? ApplicationBackground : ApplicationOverlay);
            if (error != 0) { Report("error: SteamVR init " + error, ""); return 1; }
            try { return Run(probe, parent, existing); }
            finally { VR_ShutdownInternal(); }
        }
        catch (Exception e) { Report("error: " + e.GetType().Name + " " + e.Message, ""); return 1; }
    }

    static int Run(bool probe, int parent, string existing)
    {
        int error;
        IntPtr table = VR_GetGenericInterface("FnTable:IVROverlay_029", out error);
        if (table == IntPtr.Zero || error != 0) { Report("error: no IVROverlay_029 (" + error + ")", ""); return 1; }
        if (probe) { if (place != null) Entry<Place>(table, PlaceAt)(1, place); Report("done", "SteamVR reachable"); return 0; }

        ulong overlay;
        int result = Entry<CreateOverlay>(table, CreateOverlayAt)(Utf8("lumenslash.keyboard." + Process.GetCurrentProcess().Id), Utf8("Lumen Slash keyboard"), out overlay);
        if (result != 0) { Report("error: create overlay " + result, ""); return 1; }
        try
        {
            // flag 1 = minimal: no text box of its own, every key is sent to us, also backspace
            result = Entry<ShowForOverlay>(table, ShowForOverlayAt)(overlay, 0, 0, 1, Utf8("Search"), 128, Utf8(existing), 0);
            if (result != 0) { Report("error: show keyboard " + result, ""); return 1; }
            // without a place the keyboard can appear out of sight, and the game has no controllers meanwhile
            if (place != null) Entry<Place>(table, PlaceAt)(1, place);  // 1 = standing play space
            Report("open", existing);
            PollEvent poll = Entry<PollEvent>(table, PollEventAt);
            byte[] ev = new byte[256];
            TypedText typed = new TypedText(existing);
            DateTime until = DateTime.Now.AddSeconds(60);  // counted from the last key
            while (DateTime.Now < until)
            {
                Array.Clear(ev, 0, ev.Length);
                while (poll(overlay, ev, 64))
                {
                    int type = BitConverter.ToInt32(ev, 0);
                    if (type == KeyboardCharInput)
                    {
                        Log("key " + BitConverter.ToString(ev, 12, 16));
                        typed.Keys(TypedText.FromEvent(ev));
                        if (typed.Entered) { Report("done", typed.Text); Entry<Hide>(table, HideAt)(); return 0; }
                        Report("open", typed.Text);
                        until = DateTime.Now.AddSeconds(60);
                    }
                    else if (type == KeyboardDone || type == KeyboardClosed)
                    {
                        Report("done", typed.Text);
                        return 0;
                    }
                    Array.Clear(ev, 0, ev.Length);
                }
                try { if (Process.GetProcessById(parent).HasExited) break; }
                catch (ArgumentException) { break; }
                Thread.Sleep(50);
            }
            Entry<Hide>(table, HideAt)();
            return 0;
        }
        finally { Entry<DestroyOverlay>(table, DestroyOverlayAt)(overlay); }
    }
}
