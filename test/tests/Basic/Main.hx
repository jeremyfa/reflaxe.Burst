package;

@:keep
class Main {
	public static function run(out: Out): Int {
		var n = 0;

		// Integers and floats
		final a = 7;
		final b = 2;
		out.set(n++, a + b);
		out.set(n++, a - b);
		out.set(n++, a * b);
		out.set(n++, a / b);
		out.set(n++, a % b);
		out.set(n++, Std.int(a / b));
		out.set(n++, -a % b);
		out.set(n++, a << 3);
		out.set(n++, -a >> 1);
		out.set(n++, -a >>> 28);
		out.set(n++, a & b);
		out.set(n++, a | b);
		out.set(n++, a ^ b);
		out.set(n++, ~a);

		final x = 1.5;
		final y = 0.25;
		out.set(n++, x + y);
		out.set(n++, x / y);
		out.set(n++, x % y);
		out.set(n++, Math.floor(-x));
		out.set(n++, Math.ceil(-x));
		out.set(n++, Math.round(x));
		out.set(n++, Math.sqrt(x));
		out.set(n++, Math.sin(x) * Math.cos(y));
		out.set(n++, Math.min(x, y));
		out.set(n++, Math.max(x, y));
		out.set(n++, Math.abs(-x));
		out.set(n++, Math.pow(x, 3));
		out.set(n++, Math.PI);

		// Control
		var sum = 0;
		for(i in 0...10) {
			if(i == 3) continue;
			if(i == 8) break;
			sum += i;
		}
		out.set(n++, sum);

		var k = 0;
		while(k < 100) {
			k += k < 10 ? 3 : 17;
		}
		out.set(n++, k);

		var d = 5;
		do {
			d--;
		} while(d > 2);
		out.set(n++, d);

		for(i in 0...4) {
			final v = switch(i) {
				case 0: 10;
				case 1 | 2: 20;
				case _: 30;
			}
			out.set(n++, v);
		}

		// A break inside a switch leaves the loop
		var count = 0;
		for(i in 0...10) {
			switch(i) {
				case 4: break;
				case _: count++;
			}
		}
		out.set(n++, count);

		out.set(n++, fact(6));
		out.set(n++, lerp(2, 10, 0.25));
		out.set(n++, select(true) + select(false));

		return n;
	}

	static function fact(v: Int): Int {
		return v <= 1 ? 1 : v * fact(v - 1);
	}

	static function lerp(a: Float, b: Float, t: Float = 0.5): Float {
		return a + (b - a) * t;
	}

	static function select(flag: Bool): Int {
		if(flag) {
			return 1;
		}
		return 2;
	}
}
