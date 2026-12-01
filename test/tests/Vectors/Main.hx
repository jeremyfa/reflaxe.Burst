package;

import haxe.ds.Vector;

class Buffer {
	public var data: Vector<Float>;
	public var spare: Null<Vector<Float>> = null;
	public var ints: Vector<Int> = new Vector<Int>(4);

	public function new(size: Int) {
		data = make(size, null);
	}

	public function grow(size: Int): Void {
		// The former vector is read while the new one is filled
		data = make(size, data);
	}

	public static function make(length: Int, previous: Null<Vector<Float>>): Vector<Float> {
		final state = new Vector<Float>(length);
		final kept: Int = previous != null ? previous.length : 0;
		for(i in 0...length) {
			state[i] = i < kept ? previous[i] : 0.5;
		}
		return state;
	}

	public function sum(): Float {
		var total = 0.0;
		for(i in 0...data.length) {
			total += data[i];
		}
		return total;
	}
}

@:keep
class Main {
	public static function run(out: Out): Int {
		var n = 0;

		final v = new Vector<Float>(5);
		out.set(n++, v.length);
		for(i in 0...v.length) {
			v[i] = i * 1.5;
		}
		out.set(n++, v[4]);
		v[2] += 10;
		out.set(n++, v[2]);

		// A copy of the handle shares the elements
		final w = v;
		w[0] = 42;
		out.set(n++, v[0]);

		final c = v.copy();
		c[0] = 1;
		out.set(n++, v[0] + c[0]);

		final ints = new Vector<Int>(3);
		ints[0] = 7;
		ints[1] = ints[0] * 2;
		ints[2] = ints[1]++;
		out.set(n++, ints[0] + ints[1] + ints[2]);

		final floats = new Vector<F32>(2);
		floats[0] = 0.1;
		floats[1] = floats[0] * 3;
		out.set(n++, floats[1] > 0.29 && floats[1] < 0.31 ? 1 : 0);

		final buffer = new Buffer(3);
		out.set(n++, buffer.sum());
		buffer.data[1] = 4;
		buffer.grow(6);
		out.set(n++, buffer.data.length);
		out.set(n++, buffer.sum());
		out.set(n++, buffer.spare == null ? 1 : 0);
		buffer.spare = buffer.data;
		out.set(n++, buffer.spare != null ? 1 : 0);
		buffer.ints[3] = 9;
		out.set(n++, buffer.ints[3] + buffer.ints.length);

		// Swapping two vectors
		var x = new Vector<Float>(1);
		var y = new Vector<Float>(1);
		x[0] = 1.5;
		y[0] = 7;
		final t = x;
		x = y;
		y = t;
		out.set(n++, x[0]);
		out.set(n++, y[0]);

		final filled = new Vector<Float>(3);
		filled.fill(2.5);
		out.set(n++, filled[0] + filled[1] + filled[2]);

		return n;
	}
}
