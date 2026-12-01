package;

/**
	Where a test writes its results. The same test runs in the interpreter
	of Haxe and as generated C#: both lists of numbers must match.
**/
#if burst
abstract Out(burst.Ptr<Float>) {
	public inline function set(index: Int, value: Float): Void {
		this.set(index, value);
	}
}
#else
abstract Out(Array<Float>) {
	public inline function new() {
		this = [];
	}

	public inline function set(index: Int, value: Float): Void {
		this[index] = value;
	}

	public inline function toArray(): Array<Float> {
		return this;
	}
}
#end
