class Box<T> { public var v: T; public function new(v: T) { this.v = v; } }
@:keep class Main { public static function run(out: Out): Int { final b = new Box<Int>(3); return b.v; } }
