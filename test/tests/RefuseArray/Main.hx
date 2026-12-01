@:keep class Main { public static function run(out: Out): Int { final a = [1, 2, 3]; a.push(4); var total = 0; for(i in 0...a.length) total += a[i]; return total; } }
