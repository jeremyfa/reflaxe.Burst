package burstcompiler;

#if (macro || burst_runtime)

/**
	C# reserved words, and the names the generated code keeps for itself.
**/
class Keywords {
	static final csharp = [
		"abstract", "as", "base", "bool", "break", "byte", "case", "catch", "char", "checked",
		"class", "const", "continue", "decimal", "default", "delegate", "do", "double", "else",
		"enum", "event", "explicit", "extern", "false", "finally", "fixed", "float", "for",
		"foreach", "goto", "if", "implicit", "in", "int", "interface", "internal", "is", "lock",
		"long", "namespace", "new", "null", "object", "operator", "out", "override", "params",
		"private", "protected", "public", "readonly", "ref", "return", "sbyte", "sealed", "short",
		"sizeof", "stackalloc", "static", "string", "struct", "switch", "this", "throw", "true",
		"try", "typeof", "uint", "ulong", "unchecked", "unsafe", "ushort", "using", "virtual",
		"void", "volatile", "while"
	];

	static var map: Null<Map<String, Bool>> = null;

	/**
		Locals that would collide with what a generated method declares itself.
	**/
	public static function reserved(): Array<String> {
		return ["self", "__a"];
	}

	public static function isKeyword(name: String): Bool {
		if(map == null) {
			map = [];
			for(k in csharp) map.set(k, true);
		}
		return map.exists(name);
	}

	/**
		A name that C# accepts: a keyword gets the `@` prefix, a character
		that an identifier cannot hold becomes `_`.
	**/
	public static function ident(name: String): String {
		final buf = new StringBuf();
		for(i in 0...name.length) {
			final c = name.charCodeAt(i);
			final ok = (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code)
				|| c == "_".code || (i > 0 && c >= "0".code && c <= "9".code);
			buf.addChar(ok ? c : "_".code);
		}
		final result = buf.toString();
		return isKeyword(result) ? "@" + result : result;
	}
}

#end
