using System.Globalization;
using System.Text;
using Reflaxe.Burst;
using Unity.Collections;
using Unity.Collections.LowLevel.Unsafe;
using UnityEngine;

// Level 3 of the tests of Reflaxe/Burst (see test/TestRunner.hx): runs the
// generated code of each test through its Burst entry point, in a Unity
// editor started in batch mode, and writes what it gives to a file.
public static unsafe class BurstTestRunner
{
    static readonly StringBuilder problems = new StringBuilder();

    public static void Run()
    {
        Application.logMessageReceived += OnLog;

        var text = new StringBuilder();
        double* buf = (double*)UnsafeUtility.Malloc(8 * 65536, 16, Allocator.Persistent);

        string[] names = BurstTestEntries.Names;
        for (int i = 0; i < names.Length; i++)
        {
            HxArena* arena = HxArena.Create();
            int managed = 0;
            int n = BurstTestEntries.Run(i, arena, buf, &managed);
            if (managed != 0)
            {
                // The entry point was run by the managed runtime: Burst refused the code
                problems.Append("!! ").Append(names[i]).Append(": ran as managed code, Burst did not compile it\n");
            }
            text.Append("== ").Append(names[i]).Append('\n');
            for (int k = 0; k < n; k++)
            {
                text.Append(buf[k].ToString("R", CultureInfo.InvariantCulture)).Append('\n');
            }
            HxArena.Destroy(arena);
        }

        UnsafeUtility.Free(buf, Allocator.Persistent);
        Application.logMessageReceived -= OnLog;

        System.IO.File.WriteAllText(
            System.IO.Path.Combine(Application.dataPath, "../burst-results.txt"),
            problems.ToString() + text.ToString());
    }

    static void OnLog(string message, string stackTrace, LogType type)
    {
        if (type == LogType.Error && message.Contains("Burst"))
        {
            problems.Append("!! ").Append(message.Replace('\n', ' ')).Append('\n');
        }
    }
}
