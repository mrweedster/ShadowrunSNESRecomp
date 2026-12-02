// Probe 10 helper, compiled on the Windows host with the in-box C# compiler.
//
// It reads one byte at the address given on the command line and prints what the
// OPERATING SYSTEM put in EXCEPTION_RECORD.ExceptionInformation for that read,
// as seen by a vectored exception handler -- the same fields the port's own SEH
// filter reads in runner/src/host_report.c (seh filter -> last_run_report.json).
//
// Purpose: the two crash reports in evidence/artifacts/ both record a read of
// 0xFFFFFFFFFFFFFFFF.  The probe-8B minidump puts the faulting instruction at
// atio6axx.dll + 0x874C23, "cmpq 0x238(%rdi), %rbp", with rdi = 0x77FC4F005F79AFDF
// -- an address whose high bits make it non-canonical, so %rdi+0x238 is not
// 0xFFFFFFFFFFFFFFFF.  This helper measures, one address per process, what the
// OS reports for canonical and non-canonical reads on this machine.
//
// No allocation, no writing, no registry: it either prints an exception record
// or reads one byte and exits 0.
using System;
using System.Runtime.InteropServices;

public static class Canary
{
    private delegate int VectoredHandler(IntPtr exceptionPointers);

    // kept alive for the lifetime of the process: the handler must not be
    // collected while the OS may still call it
    private static VectoredHandler g_handler;

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr AddVectoredExceptionHandler(uint first, VectoredHandler handler);

    // EXCEPTION_POINTERS -> { PEXCEPTION_RECORD, PCONTEXT }
    // EXCEPTION_RECORD   -> ExceptionCode(0) ExceptionFlags(4) ExceptionRecord(8)
    //                       ExceptionAddress(16) NumberParameters(24)
    //                       ExceptionInformation[15](32)
    private static int OnException(IntPtr pointers)
    {
        IntPtr record = Marshal.ReadIntPtr(pointers, 0);
        uint code = unchecked((uint)Marshal.ReadInt32(record, 0));
        long exceptionAddress = Marshal.ReadIntPtr(record, 16).ToInt64();
        int numberParameters = Marshal.ReadInt32(record, 24);
        long information0 = Marshal.ReadInt64(record, 32);
        long information1 = Marshal.ReadInt64(record, 40);
        Console.Out.WriteLine("    OS record: code 0x{0:X8}  ExceptionAddress 0x{1:X16}  number of parameters {2}",
            code, exceptionAddress, numberParameters);
        Console.Out.WriteLine("    OS record: Information[0] {0}  Information[1] 0x{1:X16}",
            information0, information1);
        Console.Out.Flush();
        return 0;   // EXCEPTION_CONTINUE_SEARCH: let the process die as it would
    }

    public static int Main(string[] args)
    {
        if (args.Length != 1)
        {
            Console.Out.WriteLine("usage: canary <hex address>");
            return 2;
        }
        g_handler = new VectoredHandler(OnException);
        AddVectoredExceptionHandler(1, g_handler);

        ulong raw = Convert.ToUInt64(args[0], 16);
        long address = unchecked((long)raw);
        long high = (address >> 48) & 0xFFFF;
        long bit47 = (address >> 47) & 1;
        bool canonical = (high == 0x0000 && bit47 == 0) || (high == 0xFFFF && bit47 == 1);

        Console.Out.WriteLine("    read attempt 0x{0:X16}  bits 48-63 0x{1:X4}  bit 47 {2}  {3}",
            address, high, bit47, canonical ? "canonical" : "NON-canonical");
        Console.Out.Flush();

        byte value = Marshal.ReadByte(new IntPtr(address));
        Console.Out.WriteLine("    read OK, first byte 0x{0:X2}, the handler never ran", value);
        Console.Out.Flush();
        return 0;
    }
}
