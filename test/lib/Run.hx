package;

#if !burst
/**
	Runs a test in the interpreter of Haxe and prints its results.
**/
class Run {
	static function main() {
		final out = new Out();
		final count = Main.run(out);
		final values = out.toArray();
		final buf = new StringBuf();
		for(i in 0...count) {
			buf.add(values[i]);
			buf.add("\n");
		}
		Sys.print(buf.toString());
	}
}
#end
