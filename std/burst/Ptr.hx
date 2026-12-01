package burst;

/**
	A raw pointer to values of type `T` (`T*` in C#).

	Nothing checks that what it points to is still there, nor that an index
	is within bounds.
**/
@:nativeTypeCode("{type0}*")
extern class Ptr<T> {
	@:nativeFunctionCode("{this}[{arg0}]")
	function get(index: Int): T;

	@:nativeFunctionCode("{this}[{arg0}] = {arg1}")
	function set(index: Int, value: T): Void;

	/** The pointer `count` elements further. **/
	@:nativeFunctionCode("({this} + {arg0})")
	function offset(count: Int): Ptr<T>;

	@:nativeFunctionCode("({this} == null)")
	function isNull(): Bool;
}
