package;

enum Mode {
	Off;
	Low;
	High;
}

enum abstract Level(Int) {
	var Quiet = 1;
	var Loud = 4;

	public inline function toInt(): Int {
		return this;
	}
}

class Machine {
	public var mode: Mode = Off;
	public static final GAIN: Float = 0.75;
	public static inline final STEPS: Int = 3;

	public function new() {}

	public function level(): Float {
		return switch(mode) {
			case Off: 0;
			case Low: GAIN;
			case High: GAIN * STEPS;
		}
	}
}

@:keep
class Main {
	public static function run(out: Out): Int {
		var n = 0;
		final m = new Machine();
		out.set(n++, m.level());
		m.mode = Low;
		out.set(n++, m.level());
		m.mode = High;
		out.set(n++, m.level());
		out.set(n++, m.mode == High ? 1 : 0);
		out.set(n++, m.mode != Off ? 1 : 0);
		out.set(n++, next(Off) == Low ? 1 : 0);
		final level: Level = Loud;
		out.set(n++, level.toInt() + Machine.STEPS);
		out.set(n++, level == Quiet ? 1 : 0);
		return n;
	}

	static function next(mode: Mode): Mode {
		return switch(mode) {
			case Off: Low;
			case Low: High;
			case High: Off;
		}
	}
}
