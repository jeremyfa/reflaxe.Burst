package;

// A 32 bit float in the generated code. The interpreter of Haxe has none:
// tests must not depend on the precision of this type.
#if burst
typedef F32 = Single;
#else
typedef F32 = Float;
#end
