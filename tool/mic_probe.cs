using System;
using System.Runtime.InteropServices;

public static class MicProbe {
  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern bool acordeon_engine_mic_start();

  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern void acordeon_engine_mic_stop();

  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern IntPtr acordeon_engine_mic_poll_json();

  [DllImport("acordeon_engine.dll", CallingConvention = CallingConvention.Cdecl)]
  static extern void acordeon_free_string(IntPtr s);

  public static void Main() {
    Console.WriteLine("mic_start -> " + acordeon_engine_mic_start());
    for (int i = 0; i < 3; i++) {
      IntPtr p = acordeon_engine_mic_poll_json();
      string s = p == IntPtr.Zero ? "(null)" : Marshal.PtrToStringAnsi(p);
      Console.WriteLine("poll[" + i + "] -> " + s);
      if (p != IntPtr.Zero) acordeon_free_string(p);
      System.Threading.Thread.Sleep(120);
    }
    acordeon_engine_mic_stop();
    Console.WriteLine("mic_stop OK");
  }
}
