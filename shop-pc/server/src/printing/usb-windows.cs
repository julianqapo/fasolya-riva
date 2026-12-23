// shop-pc/server/src/printing/usb-windows.cs - the small helper that reaches the USB printers of a Windows shop PC. usb-windows.ts
// compiles it once with the compiler that comes with Windows, then starts it for each look and each ticket:
//   list <class>         writes the device path of every device of that class plugged in now, one a line, and after a tab where
//                        it is plugged in (Windows' location path, the same after every restart; empty when it has none)
//   send <device> <ms>   sends the ticket on its standard input to that printer, which has <ms> for each piece
// It writes to Windows' own USB printer driver (usbprint.sys), never to the print queue. Why: the queue says "accepted" for a
// printer that is out of paper, and the ticket would be marked printed though it never came out.
// Why a program of its own and not Node: Node cannot give up a write to a device, and a printer that takes nothing would hold
// one of its few file workers forever. Here every wait has an end, and ending this program cancels whatever is left.
// Exit code of send: 0 the printer took it all, 2 it stopped taking it, 3 it says it is out of paper, 4 it could not be opened;
// anything else is a failure nobody foresaw. A dot is written for each piece taken, so the caller sees it is alive.
// Plain ASCII and C# 5 only: Windows' own compiler knows nothing newer.
using System;
using System.IO;
using System.Runtime.InteropServices;
public static class FasolyaUsb {
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr security, uint how, uint flags, IntPtr template);
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool WriteFile(IntPtr file, IntPtr data, int size, IntPtr written, IntPtr overlapped);
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool DeviceIoControl(IntPtr file, uint code, IntPtr input, int inputSize, IntPtr output, int outputSize, IntPtr returned, IntPtr overlapped);
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool GetOverlappedResult(IntPtr file, IntPtr overlapped, out int done, bool wait);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern IntPtr CreateEventW(IntPtr security, bool manual, bool initial, string name);
  // the devices of a class that are here now (cfgmgr32.h); 0 as the last input asks for those only
  [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
  static extern int CM_Get_Device_Interface_List_SizeW(out int length, ref Guid kind, string device, int flags);
  [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
  static extern int CM_Get_Device_Interface_ListW(ref Guid kind, string device, [Out] char[] list, int length, int flags);
  [StructLayout(LayoutKind.Sequential)] struct Key { public Guid kind; public int id; }
  [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
  static extern int CM_Get_Device_Interface_PropertyW(string path, ref Key key, out uint type, IntPtr value, ref int size, int flags);
  [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
  static extern int CM_Locate_DevNodeW(out uint device, string id, int flags);
  [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
  static extern int CM_Get_DevNode_PropertyW(uint device, ref Key key, out uint type, IntPtr value, ref int size, int flags);
  [DllImport("kernel32.dll")] static extern bool ResetEvent(IntPtr e);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr e, uint ms);

  const uint GENERIC_READ_WRITE = 0xC0000000, SHARE_ALL = 3, OPEN_EXISTING = 3, OVERLAPPED = 0x40000000, ASK_STATUS = 0x220030;
  const int PENDING = 997, PIECE = 4096;
  static IntPtr file, wait, over;

  // a fresh OVERLAPPED for the next request: all zero but its event
  static void Ready() {
    ResetEvent(wait);
    for (int i = 0; i < Marshal.SizeOf(typeof(System.Threading.NativeOverlapped)); i++) Marshal.WriteByte(over, i, 0);
    Marshal.WriteIntPtr(over, (int)Marshal.OffsetOf(typeof(System.Threading.NativeOverlapped), "EventHandle"), wait);
  }
  // how many bytes the request moved; -1: it failed, or its time is over
  static int Finish(bool started, uint ms) {
    if (!started && Marshal.GetLastWin32Error() != PENDING) return -1;
    if (WaitForSingleObject(wait, ms) != 0) return -1;
    int done;
    return GetOverlappedResult(file, over, out done, false) ? done : -1;
  }

  // where the device behind this path is plugged in: "PCIROOT(0)#PCI(1400)#USBROOT(0)#USB(3)"; empty when Windows does not say
  static string Where(string path) {
    Key instance = new Key { kind = new Guid("78c34fc8-104a-4aca-9ea4-524d52996e57"), id = 256 };   // DEVPKEY_Device_InstanceId
    Key places = new Key { kind = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), id = 37 };      // DEVPKEY_Device_LocationPaths
    const int MOST = 8192;
    IntPtr value = Marshal.AllocHGlobal(MOST);
    try {
      uint type, device;
      int size = MOST;
      if (CM_Get_Device_Interface_PropertyW(path, ref instance, out type, value, ref size, 0) != 0) return "";
      if (CM_Locate_DevNodeW(out device, Marshal.PtrToStringUni(value), 0) != 0) return "";
      size = MOST;
      if (CM_Get_DevNode_PropertyW(device, ref places, out type, value, ref size, 0) != 0 || size < 2) return "";
      return Marshal.PtrToStringUni(value);   // the first of the list
    } finally { Marshal.FreeHGlobal(value); }
  }

  // one plugged in between the two questions makes the list too small (26): asked again
  static int List(Guid kind) {
    for (int i = 0; i < 5; i++) {
      int length, no = CM_Get_Device_Interface_List_SizeW(out length, ref kind, null, 0);
      if (no != 0) { Console.Error.Write("Windows answer " + no); return 5; }
      char[] list = new char[length];
      no = CM_Get_Device_Interface_ListW(ref kind, null, list, length, 0);
      if (no == 26) continue;
      if (no != 0) { Console.Error.Write("Windows answer " + no); return 5; }
      foreach (string path in new string(list).Split('\0')) if (path != "") Console.Out.WriteLine(path + "\t" + Where(path));
      return 0;
    }
    return 5;
  }

  static int Send(string device, byte[] ticket, uint ms) {
    file = CreateFileW(device, GENERIC_READ_WRITE, SHARE_ALL, IntPtr.Zero, OPEN_EXISTING, OVERLAPPED, IntPtr.Zero);
    if (file == new IntPtr(-1)) { Console.Error.Write("Windows error " + Marshal.GetLastWin32Error()); return 4; }
    wait = CreateEventW(IntPtr.Zero, true, false, null);
    over = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(System.Threading.NativeOverlapped)));
    // "how are you", which a USB printer answers beside the tickets: bit 0x08 is "no error", 0x20 "out of paper". Out of paper
    // only when both say so (as Linux's driver reads it); a printer that does not answer is simply sent the ticket
    IntPtr status = Marshal.AllocHGlobal(1);
    Ready();
    int told = Finish(DeviceIoControl(file, ASK_STATUS, IntPtr.Zero, 0, status, 1, IntPtr.Zero, over), 1000);
    if (told == 1 && (Marshal.ReadByte(status) & 0x28) == 0x20) return 3;
    // a request still on its way keeps its own memory: the ticket's pieces use new ones
    wait = CreateEventW(IntPtr.Zero, true, false, null);
    over = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(System.Threading.NativeOverlapped)));
    IntPtr piece = Marshal.AllocHGlobal(PIECE);
    for (int at = 0; at < ticket.Length; ) {
      int size = Math.Min(PIECE, ticket.Length - at);
      Marshal.Copy(ticket, at, piece, size);
      Ready();
      int took = Finish(WriteFile(file, piece, size, IntPtr.Zero, over), ms);
      if (took <= 0) return 2;
      at += took;
      Console.Out.Write("."); Console.Out.Flush();
    }
    return 0;
  }

  public static void Main(string[] args) {
    int code;
    if (args[0] == "list") code = List(new Guid(args[1]));
    else {
      MemoryStream ticket = new MemoryStream();
      Console.OpenStandardInput().CopyTo(ticket);
      code = Send(args[1], ticket.ToArray(), uint.Parse(args[2]));
    }
    Console.Out.Flush();
    Environment.Exit(code);   // at once: a piece the printer never took must not hold this program open
  }
}
