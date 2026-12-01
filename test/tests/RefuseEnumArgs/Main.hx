enum Shape { Circle(r: Float); Square(s: Float); }
@:keep class Main { public static function run(out: Out): Int { final s = Circle(1.0); return switch(s) { case Circle(_): 1; case Square(_): 2; } } }
