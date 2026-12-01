interface Named { function id(): Int; }
class A implements Named { public function new() {} public function id(): Int return 1; }
@:keep class Main { public static function run(out: Out): Int { final n: Named = new A(); return n.id(); } }
