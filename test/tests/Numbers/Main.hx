package;

@:keep
class Main {
	public static function run(out: Out): Int {
		var n = 0;

		// Integers wrap around
		var big = 2147483647;
		big += 1;
		out.set(n++, big);
		var h = 17;
		for(i in 0...20) {
			h = h * 31 + i;
		}
		out.set(n++, h);

		// A Single keeps the precision of a 32 bit float
		var s: F32 = 0.1;
		s += 0.2;
		final asFloat: Float = s;
		out.set(n++, asFloat > 0.3 ? 1 : 0);
		out.set(n++, asFloat < 0.31 ? 1 : 0);

		final i = 9;
		final f: Float = i;
		out.set(n++, f / 2);
		out.set(n++, Std.int(-2.7));
		out.set(n++, Std.int(2.7));
		out.set(n++, i / 2 * 2);
		var acc = 1.0;
		acc *= 3;
		acc -= 0.5;
		acc /= 5;
		out.set(n++, acc);
		var bits = 0xF0;
		bits |= 0x0F;
		bits &= 0x3C;
		bits ^= 0x05;
		bits <<= 2;
		bits >>= 1;
		out.set(n++, bits);
		var neg = -64;
		neg >>>= 26;
		out.set(n++, neg);

		out.set(n++, Math.isNaN(Math.NaN) ? 1 : 0);
		out.set(n++, Math.isFinite(1.0 / zero()) ? 1 : 0);
		out.set(n++, 1.0 / zero());
		out.set(n++, -1.0 / zero());
		out.set(n++, Math.NaN);
		out.set(n++, Math.atan2(1, 2) + Math.exp(1) + Math.log(10) + Math.tan(0.5));
		out.set(n++, Math.ffloor(2.5) + Math.fceil(2.5) + Math.fround(2.5));

		final t = true;
		final u = false;
		out.set(n++, (t && !u) || (u && t) ? 1 : 0);
		out.set(n++, 3 > 2 == true ? 1 : 0);
		out.set(n++, (1 < 2 ? 10 : 20) + (2 <= 1 ? 1 : 2));

		return n;
	}

	static function zero(): Float {
		return 0.0;
	}
}
