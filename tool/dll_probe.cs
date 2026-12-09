using System;
using System.Runtime.InteropServices;

public static class DllTest {
  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern IntPtr acordeon_detect_chord_ffi(IntPtr notes, int count);

  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern void acordeon_free_string(IntPtr s);

  // Contrato real: puntero a bytes (MIDI 0..127) + número de notas.
  static string Call(byte[] notes) {
    IntPtr arr = Marshal.AllocHGlobal(notes.Length);
    Marshal.Copy(notes, 0, arr, notes.Length);
    IntPtr p = acordeon_detect_chord_ffi(arr, notes.Length);
    string s = p == IntPtr.Zero ? "(null)" : Marshal.PtrToStringAnsi(p);
    acordeon_free_string(p);
    Marshal.FreeHGlobal(arr);
    return s;
  }

  public static void Main() {
    Console.WriteLine("C4 E4 G4      -> " + Call(new byte[] { 60, 64, 67 }));
    Console.WriteLine("C4 E4 G4 B4   -> " + Call(new byte[] { 60, 64, 67, 71 }));
    Console.WriteLine("A4 C5 E5      -> " + Call(new byte[] { 69, 72, 76 }));
    Console.WriteLine("D4 F4 A4      -> " + Call(new byte[] { 62, 65, 69 }));
    Console.WriteLine("C4 E4 G4 Bb4  -> " + Call(new byte[] { 60, 64, 67, 70 }));
    Console.WriteLine("C4 E4 G4 A4   -> " + Call(new byte[] { 60, 64, 67, 74 }));
    Console.WriteLine("C4 F4 G4      -> " + Call(new byte[] { 60, 65, 67 }));
  }
}
