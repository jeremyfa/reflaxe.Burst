package haxe.ds;

#if macro

// Macros run in the interpreter of the compiler, where this is a plain array
abstract Vector<T>(Array<T>) {
	public var length(get, never): Int;

	public inline function new(length: Int) {
		this = [];
		untyped this.length = length;
	}

	inline function get_length(): Int return this.length;

	@:arrayAccess public inline function get(index: Int): T return this[index];

	@:arrayAccess public inline function set(index: Int, value: T): T return this[index] = value;

	public inline function toArray(): Array<T> return this.copy();

	public static inline function fromArrayCopy<T>(array: Array<T>): Vector<T> return cast array.copy();
}

#else

/**
	Support type of `haxe.ds.Vector`: a pointer to the elements and their
	number, in the arena of the object that created the vector.

	It is a value in C#: copying it copies the handle, the elements are
	shared, which is what Haxe expects of a vector. A vector that was not
	created points nowhere, and compares equal to `null`.
**/
@:nativeTypeCode("global::Reflaxe.Burst.HxVector<{type0}>")
extern class VectorData<T> {
	@:nativeFunctionCode("global::Reflaxe.Burst.HxVector<{type0}>.Alloc(__a, {arg0})")
	function new(length: Int);

	@:nativeFunctionCode("{this}.ptr[{arg0}]")
	function get(index: Int): T;

	@:nativeFunctionCode("{this}.ptr[{arg0}] = {arg1}")
	function set(index: Int, value: T): Void;

	@:nativeFunctionCode("{this}.length")
	function size(): Int;

	@:nativeFunctionCode("{this}.ptr")
	function data(): burst.Ptr<T>;
}

abstract Vector<T>(VectorData<T>) {
	public var length(get, never): Int;

	public inline function new(length: Int) {
		this = new VectorData<T>(length);
	}

	inline function get_length(): Int {
		return this.size();
	}

	@:arrayAccess public inline function get(index: Int): T {
		return this.get(index);
	}

	@:arrayAccess public inline function set(index: Int, value: T): T {
		this.set(index, value);
		return value;
	}

	public inline function fill(value: T): Void {
		for(i in 0...this.size()) {
			this.set(i, value);
		}
	}

	public inline function copy(): Vector<T> {
		final result = new Vector<T>(this.size());
		for(i in 0...this.size()) {
			result.set(i, this.get(i));
		}
		return result;
	}

	/** The pointer to the first element. **/
	public inline function toPtr(): burst.Ptr<T> {
		return this.data();
	}

	public inline function toData(): VectorData<T> {
		return this;
	}

	public static inline function fromData<T>(data: VectorData<T>): Vector<T> {
		return cast data;
	}

	public static inline function blit<T>(src: Vector<T>, srcPos: Int, dest: Vector<T>, destPos: Int, len: Int): Void {
		if(srcPos < destPos) {
			// Moving forward over itself: copy backwards, so that elements
			// are not overwritten before being read
			var i = len;
			while(i > 0) {
				i--;
				dest.set(destPos + i, src.get(srcPos + i));
			}
		}
		else {
			for(i in 0...len) {
				dest.set(destPos + i, src.get(srcPos + i));
			}
		}
	}
}

#end
