package;

abstract class Shape {
	public var id: Int;
	public var scale: Float = 2.0;

	public function new(id: Int) {
		this.id = id;
	}

	public abstract function area(): Float;

	public function describe(): Float {
		// Calls the implementation of the actual class
		return id * 1000 + area() * scale;
	}

	public function name(): Int {
		return 0;
	}
}

class Rect extends Shape {
	var w: Float;
	var h: Float;

	public function new(id: Int, w: Float, h: Float) {
		super(id);
		this.w = w;
		this.h = h;
	}

	public function area(): Float {
		return w * h;
	}

	override function name(): Int {
		return 1;
	}
}

class Square extends Rect {
	public var side: Float;

	public function new(id: Int, side: Float) {
		super(id, side, side);
		this.side = side;
	}

	override function name(): Int {
		return super.name() + 10;
	}

	override function describe(): Float {
		return super.describe() + 0.5;
	}
}

class Circle extends Shape {
	var r: Float = 1.0;
	var hits: Int = 0;

	public function new(id: Int, r: Float) {
		super(id);
		this.r = r;
	}

	public function area(): Float {
		hits++;
		return 3.0 * r * r;
	}

	public function hitCount(): Int {
		return hits;
	}
}

class Counter {
	public var value: Int = 5;
	public var next: Null<Counter> = null;

	public function new() {}

	public function add(n: Int): Counter {
		value += n;
		return this;
	}
}

// No constructor of its own: the one of its parent is used
class Tagged extends Counter {
	public var tag: Int = 9;
}

@:keep
class Main {
	public static function run(out: Out): Int {
		var n = 0;

		final rect = new Rect(1, 3, 4);
		final square = new Square(2, 5);
		final circle = new Circle(3, 2);

		out.set(n++, rect.area());
		out.set(n++, rect.describe());
		out.set(n++, rect.name());
		out.set(n++, square.area());
		out.set(n++, square.describe());
		out.set(n++, square.name());
		out.set(n++, square.side);
		out.set(n++, circle.describe());
		out.set(n++, circle.name());
		out.set(n++, circle.hitCount());

		// Through the parent type
		var shape: Shape = rect;
		out.set(n++, total(shape));
		shape = square;
		out.set(n++, total(shape));
		shape = circle;
		out.set(n++, total(shape));
		out.set(n++, circle.hitCount());
		shape.scale = 0.5;
		out.set(n++, shape.describe());
		out.set(n++, shape.id);

		final asRect: Rect = square;
		out.set(n++, asRect.name());

		// Objects that refer to each other
		final a = new Counter();
		final b = new Counter();
		a.next = b;
		a.add(1).add(2);
		b.add(10);
		out.set(n++, a.value);
		final next = a.next;
		out.set(n++, next != null ? next.value : -1);
		out.set(n++, b.next == null ? 1 : 0);

		final tagged = new Tagged();
		tagged.add(3);
		out.set(n++, tagged.value + tagged.tag);

		return n;
	}

	static function total(shape: Shape): Float {
		return shape.area() + shape.name();
	}
}
