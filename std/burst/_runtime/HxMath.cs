// Runtime of Reflaxe/Burst. Unmanaged, usable from Burst code.
#pragma warning disable

using System.Runtime.CompilerServices;

namespace Reflaxe.Burst
{
    /// <summary>The `Math` of Haxe.</summary>
    public static class HxMath
    {
        public const double PI = 3.141592653589793;
        public const double NaN = double.NaN;
        public const double POSITIVE_INFINITY = double.PositiveInfinity;
        public const double NEGATIVE_INFINITY = double.NegativeInfinity;

        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double abs(double v) { return global::System.Math.Abs(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double min(double a, double b) { return a < b ? a : (b < a ? b : (a != a ? a : b)); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double max(double a, double b) { return a > b ? a : (b > a ? b : (a != a ? a : b)); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double sin(double v) { return global::System.Math.Sin(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double cos(double v) { return global::System.Math.Cos(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double tan(double v) { return global::System.Math.Tan(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double asin(double v) { return global::System.Math.Asin(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double acos(double v) { return global::System.Math.Acos(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double atan(double v) { return global::System.Math.Atan(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double atan2(double y, double x) { return global::System.Math.Atan2(y, x); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double exp(double v) { return global::System.Math.Exp(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double log(double v) { return global::System.Math.Log(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double pow(double v, double exp) { return global::System.Math.Pow(v, exp); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double sqrt(double v) { return global::System.Math.Sqrt(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static int round(double v) { return (int)global::System.Math.Floor(v + 0.5); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static int floor(double v) { return (int)global::System.Math.Floor(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static int ceil(double v) { return (int)global::System.Math.Ceiling(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double fround(double v) { return global::System.Math.Floor(v + 0.5); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double ffloor(double v) { return global::System.Math.Floor(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static double fceil(double v) { return global::System.Math.Ceiling(v); }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static bool isNaN(double v) { return v != v; }
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static bool isFinite(double v) { return !(v != v) && v != double.PositiveInfinity && v != double.NegativeInfinity; }
    }

    /// <summary>What Burst code can use of the `Std` of Haxe.</summary>
    public static class HxStd
    {
        [MethodImpl(MethodImplOptions.AggressiveInlining)] public static int @int(double v) { return (int)v; }
    }
}
