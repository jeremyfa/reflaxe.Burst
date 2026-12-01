package burstcompiler;

#if (macro || burst_runtime)

import haxe.io.Path;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.Type;
import haxe.macro.TypeTools;

import reflaxe.DirectToStringCompiler;
import reflaxe.data.ClassFuncData;
import reflaxe.data.ClassVarData;
import reflaxe.data.EnumOptionData;
import reflaxe.input.ClassHierarchyTracker;

using StringTools;
using reflaxe.helpers.ClassFieldHelper;

typedef BArg = {
	name: String,
	type: String
}

typedef BMethod = {
	name: String,
	isStatic: Bool,
	isAbstract: Bool,
	// Declared here first, and redefined or left abstract: calls go
	// through a function that picks the implementation from the object
	isVirtualRoot: Bool,
	args: Array<BArg>,
	ret: String,
	body: Null<String>
}

typedef BField = {
	name: String,
	type: String
}

typedef BCtor = {
	args: Array<BArg>,
	body: String
}

typedef BClass = {
	id: String,
	cls: ClassType,
	ns: String,
	name: String,
	full: String,
	superId: Null<String>,
	isAbstract: Bool,
	// Only static members: nothing of an object is generated for it
	isStaticOnly: Bool,
	fields: Array<BField>,
	constants: Array<String>,
	methods: Array<BMethod>,
	ctor: Null<BCtor>
}

typedef BEnum = {
	ns: String,
	name: String,
	options: Array<String>
}

/**
	Compiles Haxe to C# that the Burst compiler of Unity accepts: unmanaged
	structs reached through pointers, static methods, no object of the
	garbage collector.

	- A class is an `unsafe struct`. Its instances live in the arena of the
	  object that created them and are always handled through a pointer.
	- An instance method is a static method that takes that pointer first.
	- The fields of a parent class come first in the struct of a child, so a
	  pointer to the child reads as a pointer to the parent.
	- A method that is redefined is called through a generated function that
	  picks the implementation from the type stored in the object.
	- Every static method takes the arena first: what it allocates belongs
	  to the object on whose behalf it runs.

	What Burst cannot express is refused with an error at its Haxe position.
**/
class Compiler extends DirectToStringCompiler {
	static inline final RT = "global::Reflaxe.Burst";

	final compiled: Map<String, BClass> = [];
	final compiledOrder: Array<BClass> = [];
	final compiledEnums: Array<BEnum> = [];

	var rootNamespace: String = "HxBurst";

	// What the method being compiled needs to know
	var curClass: Null<ClassType> = null;
	var curRet: Null<Type> = null;
	var curStatic: Bool = false;
	var tempId: Int = 0;

	public function new() {
		super();
	}

	// ----------------------------------------------------------------
	// Errors

	function fail(message: String, pos: Position): Dynamic {
		return Context.error("Reflaxe/Burst: " + message, pos);
	}

	function refuse(what: String, why: String, pos: Position): Dynamic {
		return fail(what + " cannot be used in Burst code: " + why, pos);
	}

	// ----------------------------------------------------------------
	// Names

	public override function onCompileStart() {
		final ns = Context.definedValue("burst-namespace");
		if(ns != null && ns.length > 0) {
			rootNamespace = ns;
		}
	}

	function namespaceOf(pack: Array<String>): String {
		final parts = rootNamespace.split(".");
		for(p in pack) parts.push(p);
		return parts.map(Keywords.ident).join(".");
	}

	function classId(c: ClassType): String {
		return c.pack.concat([c.name]).join(".");
	}

	function classFull(c: ClassType): String {
		return "global::" + namespaceOf(c.pack) + "." + Keywords.ident(c.name);
	}

	function nativePath(meta: MetaAccess): Null<String> {
		return metaString(meta, ":native");
	}

	function metaString(meta: MetaAccess, name: String): Null<String> {
		for(m in meta.extract(name)) {
			if(m.params != null && m.params.length > 0) {
				switch(m.params[0].expr) {
					case EConst(CString(s, _)): return s;
					case _:
				}
			}
		}
		return null;
	}

	// The C# name of each local of the method being compiled. C# refuses a
	// name that is declared twice in nested scopes, in whatever order, where
	// Haxe only sees two variables: every local gets a name of its own.
	var localNames: Map<Int, String> = [];
	var usedNames: Map<String, Bool> = [];

	function resetLocals(args: Array<String>) {
		localNames = [];
		usedNames = [];
		for(a in args) usedNames.set(a, true);
		tempId = 0;
	}

	/**
		The name of a local that is read or written. One that was not
		declared in the body is an argument, which keeps its name.
	**/
	function localName(v: TVar): String {
		final known = localNames.get(v.id);
		if(known != null) return known;
		final name = Keywords.ident(compileVarName(v.name));
		localNames.set(v.id, name);
		usedNames.set(name, true);
		return name;
	}

	function declareLocal(v: TVar): String {
		final base = Keywords.ident(compileVarName(v.name));
		var name = base;
		var n = 1;
		while(usedNames.exists(name)) {
			name = base + "_" + (n++);
		}
		localNames.set(v.id, name);
		usedNames.set(name, true);
		return name;
	}

	// ----------------------------------------------------------------
	// Types

	/**
		The C# type of a Haxe type.
	**/
	public function csType(t: Null<Type>, pos: Position): String {
		if(t == null) return fail("a type could not be inferred here, give it explicitly", pos);
		switch(t) {
			case TMono(ref): {
				final inner = ref.get();
				if(inner == null) return fail("a type could not be inferred here, give it explicitly", pos);
				return csType(inner, pos);
			}
			case TLazy(f): return csType(f(), pos);
			case TType(_, _): return csType(Context.follow(t, true), pos);
			case TAbstract(aRef, params): {
				final a = aRef.get();
				final code = metaString(a.meta, ":nativeTypeCode");
				if(code != null) return applyTypeCode(code, params, pos);
				final path = a.pack.concat([a.name]).join(".");
				switch(path) {
					case "Int": return "int";
					case "Float": return "double";
					case "Single": return "float";
					case "Bool": return "bool";
					case "Void": return "void";
					case "UInt": return "uint";
					case "Null": {
						final inner = csType(params[0], pos);
						if(isNullableCs(inner)) return inner;
						return refuse("Null<" + TypeTools.toString(params[0]) + ">",
							"only objects, vectors and pointers can be null, a value such as a number is always there", pos);
					}
					case _:
				}
				if(a.meta.has(":coreType")) {
					return refuse("the type " + path, "it has no equivalent in unmanaged C#", pos);
				}
				return csType(TypeTools.applyTypeParameters(a.type, a.params, params), pos);
			}
			case TInst(cRef, params): {
				final c = cRef.get();
				switch(c.kind) {
					case KTypeParameter(_):
						return refuse("the type parameter " + c.name, "type parameters are only supported by the types of the target itself (haxe.ds.Vector, burst.Ptr)", pos);
					case _:
				}
				final code = metaString(c.meta, ":nativeTypeCode");
				if(code != null) return applyTypeCode(code, params, pos);
				final path = classId(c);
				switch(path) {
					case "String":
						return refuse("String", "a string is an object of the garbage collector", pos);
					case "Array":
						return refuse("Array", "an array is an object of the garbage collector, use haxe.ds.Vector for a fixed-size one", pos);
					case _:
				}
				if(c.isExtern) {
					final native = nativePath(c.meta);
					if(native != null) return "global::" + native;
					return refuse("the extern class " + path, "it has neither @:native nor @:nativeTypeCode to tell its C# type", pos);
				}
				if(c.isInterface) {
					return refuse("the interface " + path, "interfaces need a table of virtual methods, which unmanaged code has not", pos);
				}
				if(c.params.length > 0) {
					return refuse("the generic class " + path, "type parameters are only supported by the types of the target itself (haxe.ds.Vector, burst.Ptr)", pos);
				}
				addModuleTypeForCompilation(TClassDecl(cRef));
				return classFull(c) + "*";
			}
			case TEnum(eRef, _): {
				final e = eRef.get();
				addModuleTypeForCompilation(TEnumDecl(eRef));
				return "global::" + namespaceOf(e.pack) + "." + Keywords.ident(e.name);
			}
			case TDynamic(_):
				return refuse("Dynamic", "its values are objects of the garbage collector", pos);
			case TAnonymous(_):
				return refuse("an anonymous structure", "it is an object of the garbage collector, use a class", pos);
			case TFun(_, _):
				return refuse("a function value", "it captures an object of the garbage collector", pos);
		}
	}

	function applyTypeCode(code: String, params: Array<Type>, pos: Position): String {
		var result = code;
		for(i in 0...params.length) {
			if(result.indexOf("{type" + i + "}") != -1) {
				result = result.replace("{type" + i + "}", csType(params[i], pos));
			}
		}
		return result;
	}

	function isPointerCs(cs: String): Bool {
		return cs.endsWith("*");
	}

	function isVectorCs(cs: String): Bool {
		return cs.startsWith(RT + ".HxVector<");
	}

	function isNullableCs(cs: String): Bool {
		return isPointerCs(cs) || isVectorCs(cs);
	}

	static final numericRank: Map<String, Int> = [
		"sbyte" => 1, "byte" => 1, "short" => 2, "ushort" => 2, "int" => 3, "uint" => 3,
		"long" => 4, "ulong" => 4, "float" => 5, "double" => 6
	];

	/**
		What C# needs for a value of one type to be given where another one
		is expected. Haxe already checked that the conversion is allowed.
	**/
	function coerceCs(code: String, from: Null<String>, to: String): String {
		if(code == "null") {
			return isVectorCs(to) ? "default(" + to + ")" : "null";
		}
		if(from == null || from == to) return code;
		if(numericRank.exists(from) && numericRank.exists(to)) {
			final a = numericRank.get(from);
			final b = numericRank.get(to);
			// A wider type of the same family takes the value as it is
			final widening = b > a && !(from == "int" && to == "uint") && !(to.charAt(0) == "u" && from.charAt(0) != "u" && from != "byte")
				&& !(to == "ulong");
			return widening ? code : "(" + to + ")(" + code + ")";
		}
		if(isPointerCs(from) && isPointerCs(to)) {
			return "(" + to + ")(" + code + ")";
		}
		return code;
	}

	function typeOrNull(t: Type, pos: Position): Null<String> {
		return switch(t) {
			case TMono(ref) if(ref.get() == null): null;
			case _: csType(t, pos);
		}
	}

	function coerce(e: TypedExpr, to: Type): String {
		final code = operand(e);
		final toCs = csType(to, e.pos);
		if(isNullConst(e)) return coerceCs("null", null, toCs);
		return coerceCs(code, typeOrNull(e.t, e.pos), toCs);
	}

	function isNullConst(e: TypedExpr): Bool {
		return switch(e.expr) {
			case TConst(TNull): true;
			case TMeta(_, e1) | TParenthesis(e1) | TCast(e1, null): isNullConst(e1);
			case _: false;
		}
	}

	// ----------------------------------------------------------------
	// Classes

	public function compileClassImpl(classType: ClassType, varFields: Array<ClassVarData>, funcFields: Array<ClassFuncData>): Null<String> {
		final id = classId(classType);
		if(compiled.exists(id)) return null;

		if(classType.isInterface) {
			refuse("the interface " + id, "interfaces need a table of virtual methods, which unmanaged code has not", classType.pos);
		}
		if(classType.params.length > 0) {
			refuse("the generic class " + id, "type parameters are only supported by the types of the target itself (haxe.ds.Vector, burst.Ptr)", classType.pos);
		}

		var superId: Null<String> = null;
		if(classType.superClass != null) {
			final sup = classType.superClass.t;
			if(sup.get().isExtern) {
				refuse("extending the extern class " + classId(sup.get()), "its layout is not known", classType.pos);
			}
			superId = classId(sup.get());
			addModuleTypeForCompilation(TClassDecl(sup));
		}

		final result: BClass = {
			id: id,
			cls: classType,
			ns: namespaceOf(classType.pack),
			name: Keywords.ident(classType.name),
			full: classFull(classType),
			superId: superId,
			isAbstract: classType.isAbstract,
			isStaticOnly: false,
			fields: [],
			constants: [],
			methods: [],
			ctor: null
		};
		compiled.set(id, result);
		compiledOrder.push(result);

		curClass = classType;

		// Fields. Their default values are set by the constructor: `inits`
		// is only used for a class that Haxe gave no constructor to.
		final inits: Array<String> = [];
		for(v in varFields) {
			final field = v.field;
			if(v.isStatic) {
				final constant = compileConstant(v);
				if(constant != null) result.constants.push(constant);
				continue;
			}
			final type = csType(field.type, field.pos);
			result.fields.push({ name: Keywords.ident(field.name), type: type });
			final init = v.findDefaultExpr();
			if(init != null) {
				curStatic = false;
				curRet = null;
				resetLocals([]);
				inits.push("\t\t\tself->" + Keywords.ident(field.name) + " = " + coerce(init, field.type) + ";\n");
			}
		}

		var ctorData: Null<ClassFuncData> = null;
		for(f in funcFields) {
			if(f.field.name == "new") {
				ctorData = f;
				continue;
			}
			if(f.field.isExtern) continue;
			result.methods.push(compileMethod(classType, f));
		}

		result.isStaticOnly = superId == null && ctorData == null && result.fields.length == 0
			&& result.methods.filter(m -> !m.isStatic).length == 0;
		if(!result.isStaticOnly) {
			result.ctor = compileCtor(classType, ctorData, inits);
		}

		curClass = null;
		return null;
	}

	function compileConstant(v: ClassVarData): Null<String> {
		final field = v.field;
		// What Haxe keeps of the metadata of a class for its reflection
		if(field.name == "__meta__" || field.name == "__rtti") return null;
		final expr = field.expr();
		final isInline = switch(field.kind) {
			case FVar(AccInline, _): true;
			case _: false;
		}
		if(expr == null) {
			if(isInline) return null;
			return refuse("the static variable " + field.name, "Burst code has no global state, only constants", field.pos);
		}
		final literal = constantLiteral(expr);
		if(literal == null) {
			// A value that Haxe copies where it is used needs no declaration
			if(isInline) return null;
			return refuse("the static variable " + field.name, "Burst code has no global state, only constants with a literal value", field.pos);
		}
		if(!field.isFinal && !isInline) {
			return refuse("the static variable " + field.name, "Burst code has no global state: declare it `static final` if it never changes", field.pos);
		}
		final type = csType(field.type, field.pos);
		return "\t\tpublic const " + type + " " + Keywords.ident(field.name) + " = " + coerceCs(literal.code, literal.type, type) + ";\n";
	}

	function constantLiteral(e: TypedExpr): Null<{ code: String, type: String }> {
		return switch(e.expr) {
			case TConst(TInt(i)): { code: Std.string(i), type: "int" };
			case TConst(TFloat(s)): { code: floatLiteral(s), type: "double" };
			case TConst(TBool(b)): { code: b ? "true" : "false", type: "bool" };
			case TMeta(_, e1) | TParenthesis(e1) | TCast(e1, null): constantLiteral(e1);
			case TUnop(OpNeg, false, e1): {
				final inner = constantLiteral(e1);
				inner == null ? null : { code: "-" + inner.code, type: inner.type };
			}
			case _: null;
		}
	}

	function compileArgs(f: ClassFuncData): Array<BArg> {
		final args: Array<BArg> = [];
		for(a in f.args) {
			// The name the body uses, which a preprocessor may have changed
			final name = Keywords.ident(compileVarName(a.getName()));
			args.push({ name: name, type: csType(a.type, f.field.pos) });
		}
		return args;
	}

	function compileMethod(classType: ClassType, f: ClassFuncData): BMethod {
		final field = f.field;
		curStatic = f.isStatic;
		curRet = f.ret;
		final args = compileArgs(f);
		resetLocals([for(a in args) a.name]);

		final isAbstract = field.isAbstract;
		var body: Null<String> = null;
		if(!isAbstract) {
			if(f.expr == null) {
				fail("the method " + field.name + " has no body", field.pos);
			}
			body = statements(f.expr, "\t\t\t");
		}

		var isVirtualRoot = false;
		if(!f.isStatic) {
			final root = rootOf(classType, field.name);
			if(classId(root.cls) == classId(classType)) {
				isVirtualRoot = isVirtual(root.cls, root.field);
			}
		}

		return {
			name: Keywords.ident(field.name),
			isStatic: f.isStatic,
			isAbstract: isAbstract,
			isVirtualRoot: isVirtualRoot,
			args: args,
			ret: csType(f.ret, field.pos),
			body: body
		};
	}

	function compileCtor(classType: ClassType, f: Null<ClassFuncData>, inits: Array<String>): BCtor {
		curStatic = false;
		curRet = null;

		if(f != null) {
			// Haxe already wrote the default values of the fields at the
			// start of the constructor it gives us
			final args = compileArgs(f);
			resetLocals([for(a in args) a.name]);
			final body = f.expr != null ? statements(f.expr, "\t\t\t") : "";
			return { args: args, body: body };
		}

		// No constructor of its own: the one of the nearest parent that has
		// one is called with the same arguments
		final parent = parentWithCtor(classType);
		if(parent == null) {
			return { args: [], body: inits.join("") };
		}
		final args: Array<BArg> = [];
		switch(Context.follow(parent.constructor.get().type)) {
			case TFun(targs, _): {
				for(i in 0...targs.length) {
					args.push({ name: "a" + i, type: csType(targs[i].t, classType.pos) });
				}
			}
			case _:
		}
		final call = "\t\t\t" + classFull(parent) + ".__ctor((" + classFull(parent) + "*)self"
			+ [for(a in args) ", " + a.name].join("") + ");\n";
		return { args: args, body: inits.join("") + call };
	}

	function parentWithCtor(c: ClassType): Null<ClassType> {
		var cur = c.superClass != null ? c.superClass.t.get() : null;
		while(cur != null) {
			if(cur.constructor != null) return cur;
			cur = cur.superClass != null ? cur.superClass.t.get() : null;
		}
		return null;
	}

	/**
		The topmost class that declares a method of this name.
	**/
	function rootOf(c: ClassType, name: String): { cls: ClassType, field: ClassField } {
		var result: Null<{ cls: ClassType, field: ClassField }> = null;
		var cur: Null<ClassType> = c;
		while(cur != null) {
			for(f in cur.fields.get()) {
				if(f.name == name) {
					result = { cls: cur, field: f };
					break;
				}
			}
			cur = cur.superClass != null ? cur.superClass.t.get() : null;
		}
		if(result == null) throw "Reflaxe/Burst: no method " + name + " in " + classId(c);
		return result;
	}

	/**
		The nearest class, from this one up, that gives a body to a method.
	**/
	function implOf(c: ClassType, name: String): Null<ClassType> {
		var cur: Null<ClassType> = c;
		while(cur != null) {
			for(f in cur.fields.get()) {
				if(f.name == name && !f.isAbstract) return cur;
			}
			cur = cur.superClass != null ? cur.superClass.t.get() : null;
		}
		return null;
	}

	function isVirtual(root: ClassType, field: ClassField): Bool {
		return field.isAbstract || ClassHierarchyTracker.funcHasChildOverride(root, field, false);
	}

	public function compileEnumImpl(enumType: EnumType, constructs: Array<EnumOptionData>): Null<String> {
		final options: Array<String> = [];
		for(c in constructs) {
			if(c.args.length > 0) {
				refuse("the enum " + enumType.name, "its constructor " + c.name + " takes arguments, and such a value is an object of the garbage collector", c.field.pos);
			}
			options.push(Keywords.ident(c.name));
		}
		compiledEnums.push({
			ns: namespaceOf(enumType.pack),
			name: Keywords.ident(enumType.name),
			options: options
		});
		return null;
	}

	// ----------------------------------------------------------------
	// Statements

	function statements(e: TypedExpr, ind: String): String {
		return switch(e.expr) {
			case TBlock(el): [for(x in el) statement(x, ind)].join("");
			case _: statement(e, ind);
		}
	}

	function block(e: TypedExpr, ind: String): String {
		return "{\n" + statements(e, ind + "\t") + ind + "}";
	}

	function statement(e: TypedExpr, ind: String): String {
		switch(e.expr) {
			case TBlock(_):
				return ind + block(e, ind) + "\n";
			case TMeta(_, e1) | TParenthesis(e1):
				return statement(e1, ind);
			case TVar(v, init): {
				final type = csType(v.t, e.pos);
				final value = init != null ? coerce(init, v.t) : "default";
				return ind + type + " " + declareLocal(v) + " = " + value + ";\n";
			}
			case TIf(cond, eif, eelse): {
				var result = ind + "if (" + ce(cond) + ") " + block(eif, ind);
				if(eelse != null) {
					switch(unwrap(eelse).expr) {
						case TIf(_, _, _): {
							// `else if`: the nested statement starts on this line
							result += " else " + statement(eelse, ind).ltrim();
							return result;
						}
						case _: result += " else " + block(eelse, ind);
					}
				}
				return result + "\n";
			}
			case TWhile(cond, body, normalWhile): {
				return if(normalWhile) {
					ind + "while (" + ce(cond) + ") " + block(body, ind) + "\n";
				} else {
					ind + "do " + block(body, ind) + " while (" + ce(cond) + ");\n";
				}
			}
			case TFor(_, _, _):
				return refuse("this loop", "it walks an iterator, which is an object of the garbage collector: loop over a range of integers", e.pos);
			case TReturn(null):
				return ind + "return;\n";
			case TReturn(value): {
				if(curRet == null) return fail("a constructor cannot return a value", e.pos);
				return ind + "return " + coerce(value, curRet) + ";\n";
			}
			case TBreak:
				return ind + "break;\n";
			case TContinue:
				return ind + "continue;\n";
			case TSwitch(subject, cases, edef): {
				// Written as a chain of tests: a `break` inside it still
				// leaves the enclosing loop, as it does in Haxe
				var name = "__sw" + (tempId++);
				while(usedNames.exists(name)) name = "__sw" + (tempId++);
				usedNames.set(name, true);
				var result = ind + "{\n";
				final inner = ind + "\t";
				result += inner + csType(subject.t, subject.pos) + " " + name + " = " + ce(subject) + ";\n";
				var first = true;
				for(c in cases) {
					final tests = [for(v in c.values) name + " == " + operand(v)].join(" || ");
					result += (first ? inner + "if (" : " else if (") + tests + ") " + block(c.expr, inner);
					first = false;
				}
				if(edef != null) {
					result += first ? inner + block(edef, inner) : " else " + block(edef, inner);
				}
				return result + "\n" + ind + "}\n";
			}
			case TThrow(_):
				return refuse("throw", "an exception is an object of the garbage collector", e.pos);
			case TTry(_, _):
				return refuse("try", "an exception is an object of the garbage collector", e.pos);
			case _:
		}

		// Anything else is an expression. C# only takes a call, an
		// assignment or an increment as a statement.
		final inner = unwrap(e);
		final allowed = switch(inner.expr) {
			case TCall(_, _) | TNew(_, _, _): true;
			case TBinop(OpAssign, _, _) | TBinop(OpAssignOp(_), _, _): true;
			case TUnop(OpIncrement, _, _) | TUnop(OpDecrement, _, _): true;
			case _: false;
		}
		if(!allowed) return "";
		return ind + ce(inner) + ";\n";
	}

	function unwrap(e: TypedExpr): TypedExpr {
		return switch(e.expr) {
			case TMeta(_, e1) | TParenthesis(e1): unwrap(e1);
			case _: e;
		}
	}

	// ----------------------------------------------------------------
	// Expressions

	inline function ce(e: TypedExpr): String {
		return compileExpressionOrError(e);
	}

	/**
		An expression that is used inside another one.
	**/
	function operand(e: TypedExpr): String {
		final code = ce(e);
		return switch(unwrap(e).expr) {
			case TBinop(_, _, _) | TIf(_, _, _) | TCast(_, _) | TUnop(_, _, _): "(" + code + ")";
			case TConst(TInt(i)) if(i < 0): "(" + code + ")";
			case TConst(TFloat(s)) if(s.startsWith("-")): "(" + code + ")";
			case _: code;
		}
	}

	function floatLiteral(s: String): String {
		var result = s;
		if(result.startsWith(".")) result = "0" + result;
		if(result.indexOf(".") == -1 && result.indexOf("e") == -1 && result.indexOf("E") == -1) result += ".0";
		if(result.endsWith(".")) result += "0";
		return result;
	}

	public function compileExpressionImpl(e: TypedExpr, topLevel: Bool): Null<String> {
		switch(e.expr) {
			case TConst(c): {
				return switch(c) {
					case TInt(i): Std.string(i);
					case TFloat(s): floatLiteral(s);
					case TBool(b): b ? "true" : "false";
					case TNull: "null";
					case TThis: {
						if(curStatic) fail("`this` used in a static method", e.pos);
						"self";
					}
					case TString(_): refuse("a string", "it is an object of the garbage collector", e.pos);
					case TSuper: fail("`super` can only be used to call a method of the parent class", e.pos);
				}
			}
			case TLocal(v):
				return localName(v);
			case TParenthesis(e1):
				return ce(e1);
			case TMeta(_, e1):
				return ce(e1);
			case TField(obj, fa):
				return compileField(e, obj, fa);
			case TCall(callee, args):
				return compileCall(e, callee, args);
			case TNew(cRef, params, args):
				return compileNew(e, cRef, params, args);
			case TBinop(op, a, b):
				return compileBinop(e, op, a, b);
			case TUnop(op, postFix, e1): {
				final inner = operand(e1);
				return switch(op) {
					case OpIncrement: postFix ? inner + "++" : "++" + inner;
					case OpDecrement: postFix ? inner + "--" : "--" + inner;
					case OpNot: "!" + inner;
					case OpNeg: "-" + inner;
					case OpNegBits: "~" + inner;
					case OpSpread: refuse("the spread operator", "rest arguments are an array of the garbage collector", e.pos);
				}
			}
			case TIf(cond, eif, eelse): {
				if(eelse == null) return fail("an `if` used as a value needs an `else`", e.pos);
				return operand(cond) + " ? " + coerce(eif, e.t) + " : " + coerce(eelse, e.t);
			}
			case TCast(e1, null): {
				final to = csType(e.t, e.pos);
				if(isNullConst(e1)) return coerceCs("null", null, to);
				final from = typeOrNull(e1.t, e1.pos);
				final code = operand(e1);
				if(from == null || from == to) return code;
				// An explicit cast is always written, whatever the direction
				if((numericRank.exists(from) && numericRank.exists(to)) || (isPointerCs(from) && isPointerCs(to))) {
					return "(" + to + ")(" + code + ")";
				}
				return code;
			}
			case TCast(_, _):
				return refuse("a checked cast", "it needs the type information of the garbage collector", e.pos);
			case TArray(a, index):
				return operand(a) + "[" + ce(index) + "]";
			case TEnumIndex(e1):
				return "(int)(" + ce(e1) + ")";
			case TTypeExpr(_):
				return fail("a type cannot be used as a value", e.pos);
			case TBlock(_):
				return fail("a block cannot be used as a value here", e.pos);
			case TFunction(_):
				return refuse("a function value", "it captures an object of the garbage collector", e.pos);
			case TObjectDecl(_):
				return refuse("an anonymous structure", "it is an object of the garbage collector, use a class", e.pos);
			case TArrayDecl(_):
				return refuse("an array", "it is an object of the garbage collector, use haxe.ds.Vector for a fixed-size one", e.pos);
			case TEnumParameter(_, _, _):
				return refuse("an enum with arguments", "such a value is an object of the garbage collector", e.pos);
			case TIdent(name):
				return fail("unknown identifier " + name, e.pos);
			case TThrow(_):
				return refuse("throw", "an exception is an object of the garbage collector", e.pos);
			case _:
				return fail("this expression cannot be used as a value", e.pos);
		}
	}

	function staticClassCs(c: ClassType, pos: Position): String {
		final path = classId(c);
		switch(path) {
			case "Math": return RT + ".HxMath";
			case "Std": return RT + ".HxStd";
			case _:
		}
		if(c.isExtern) {
			final native = nativePath(c.meta);
			if(native == null) {
				return refuse("the extern class " + path, "it has no @:native to tell its C# name", pos);
			}
			return "global::" + native;
		}
		return classFull(c);
	}

	function isNativeStatic(c: ClassType): Bool {
		return c.isExtern || classId(c) == "Math" || classId(c) == "Std";
	}

	function fieldCsName(cf: ClassField): String {
		final native = nativePath(cf.meta);
		return native != null ? native : Keywords.ident(cf.name);
	}

	function compileField(e: TypedExpr, obj: TypedExpr, fa: FieldAccess): String {
		switch(fa) {
			case FInstance(cRef, params, cfRef): {
				final c = cRef.get();
				final cf = cfRef.get();
				switch(cf.kind) {
					case FMethod(_):
						return refuse("a method used as a value", "it captures an object of the garbage collector", e.pos);
					case _:
				}
				if(c.isExtern) {
					final code = metaString(cf.meta, ":nativeVariableCode");
					if(code != null) {
						return applyTypeCode(code.replace("{this}", operand(obj)), params, e.pos);
					}
					// The extern types of the target are values, or pointers to values
					final sep = isPointerCs(csType(obj.t, obj.pos)) ? "->" : ".";
					return operand(obj) + sep + fieldCsName(cf);
				}
				return operand(obj) + "->" + Keywords.ident(cf.name);
			}
			case FStatic(cRef, cfRef): {
				final c = cRef.get();
				final cf = cfRef.get();
				switch(cf.kind) {
					case FMethod(_):
						return refuse("a method used as a value", "it captures an object of the garbage collector", e.pos);
					case _:
				}
				if(!isNativeStatic(c)) {
					addModuleTypeForCompilation(TClassDecl(cRef));
				}
				return staticClassCs(c, e.pos) + "." + fieldCsName(cf);
			}
			case FEnum(eRef, ef): {
				addModuleTypeForCompilation(TEnumDecl(eRef));
				final en = eRef.get();
				return "global::" + namespaceOf(en.pack) + "." + Keywords.ident(en.name) + "." + Keywords.ident(ef.name);
			}
			case FClosure(_, _):
				return refuse("a method used as a value", "it captures an object of the garbage collector", e.pos);
			case FAnon(_):
				return refuse("an anonymous structure", "it is an object of the garbage collector, use a class", e.pos);
			case FDynamic(_):
				return refuse("Dynamic", "its values are objects of the garbage collector", e.pos);
		}
	}

	/**
		The arguments of a call, each one given as the parameter expects it.
	**/
	function callArgs(args: Array<TypedExpr>, fieldType: Type, pos: Position): Array<String> {
		final expected: Array<Type> = switch(Context.follow(fieldType)) {
			case TFun(targs, _): [for(a in targs) a.t];
			case _: [];
		}
		final result: Array<String> = [];
		for(i in 0...args.length) {
			if(i < expected.length) {
				result.push(coerce(args[i], expected[i]));
			} else {
				result.push(ce(args[i]));
			}
		}
		if(args.length < expected.length) {
			fail("this call misses arguments: optional arguments need a default value", pos);
		}
		return result;
	}

	function withDefaults(cf: ClassField, c: ClassType, isStatic: Bool, args: Array<TypedExpr>): Array<TypedExpr> {
		final data = cf.findFuncData(c, isStatic);
		return data != null ? data.replacePadNullsWithDefaults(args) : args;
	}

	function applyFunctionCode(code: String, thisCode: Null<String>, args: Array<String>, params: Array<Type>, pos: Position): String {
		var result = code;
		if(thisCode != null) result = result.replace("{this}", thisCode);
		for(i in 0...args.length) {
			result = result.replace("{arg" + i + "}", args[i]);
		}
		return applyTypeCode(result, params, pos);
	}

	function compileCall(e: TypedExpr, callee: TypedExpr, args: Array<TypedExpr>): String {
		final target = unwrap(callee);
		switch(target.expr) {
			// super(...)
			case TConst(TSuper): {
				if(curClass == null) return fail("`super` used outside of a class", e.pos);
				final parent = parentWithCtor(curClass);
				if(parent == null) return "";
				final ctor = parent.constructor.get();
				final list = callArgs(withDefaults(ctor, parent, false, args), ctor.type, e.pos);
				return classFull(parent) + ".__ctor((" + classFull(parent) + "*)self" + [for(a in list) ", " + a].join("") + ")";
			}
			case TField(obj, FInstance(cRef, params, cfRef)): {
				final c = cRef.get();
				final cf = cfRef.get();
				final fieldType = TypeTools.applyTypeParameters(cf.type, c.params, params);

				if(c.isExtern) {
					final list = callArgs(args, fieldType, e.pos);
					final code = metaString(cf.meta, ":nativeFunctionCode");
					if(code != null) {
						return applyFunctionCode(code, operand(obj), list, params, e.pos);
					}
					final sep = isPointerCs(csType(obj.t, obj.pos)) ? "->" : ".";
					return operand(obj) + sep + fieldCsName(cf) + "(" + list.join(", ") + ")";
				}

				final list = callArgs(withDefaults(cf, c, false, args), fieldType, e.pos);

				// super.method(...): the implementation of the parent, directly
				final isSuper = switch(unwrap(obj).expr) {
					case TConst(TSuper): true;
					case _: false;
				}
				if(isSuper) {
					final impl = implOf(c, cf.name);
					if(impl == null) return fail("the parent class gives no body to " + cf.name, e.pos);
					return classFull(impl) + "." + Keywords.ident(cf.name) + "((" + classFull(impl) + "*)self" + [for(a in list) ", " + a].join("") + ")";
				}

				final root = rootOf(c, cf.name);
				if(isVirtual(root.cls, root.field)) {
					return classFull(root.cls) + "." + Keywords.ident(cf.name) + "__d((" + classFull(root.cls) + "*)" + operand(obj)
						+ [for(a in list) ", " + a].join("") + ")";
				}
				final impl = implOf(c, cf.name);
				if(impl == null) return fail("no class gives a body to " + cf.name, e.pos);
				final self = classId(impl) == classIdOfExpr(obj) ? operand(obj) : "(" + classFull(impl) + "*)" + operand(obj);
				return classFull(impl) + "." + Keywords.ident(cf.name) + "(" + self + [for(a in list) ", " + a].join("") + ")";
			}
			case TField(_, FStatic(cRef, cfRef)): {
				final c = cRef.get();
				final cf = cfRef.get();
				if(isNativeStatic(c)) {
					final list = callArgs(args, cf.type, e.pos);
					final code = metaString(cf.meta, ":nativeFunctionCode");
					if(code != null) {
						return applyFunctionCode(code, null, list, [], e.pos);
					}
					return staticClassCs(c, e.pos) + "." + fieldCsName(cf) + "(" + list.join(", ") + ")";
				}
				if(classId(c) == "haxe.Log") {
					return refuse("trace", "it builds a string, which is an object of the garbage collector", e.pos);
				}
				addModuleTypeForCompilation(TClassDecl(cRef));
				final list = callArgs(withDefaults(cf, c, true, args), cf.type, e.pos);
				return classFull(c) + "." + Keywords.ident(cf.name) + "(__a" + [for(a in list) ", " + a].join("") + ")";
			}
			case TField(_, FEnum(_, _)):
				return refuse("an enum with arguments", "such a value is an object of the garbage collector", e.pos);
			case _:
		}
		return refuse("calling a function value", "it is an object of the garbage collector", e.pos);
	}

	function classIdOfExpr(e: TypedExpr): Null<String> {
		return switch(Context.follow(e.t)) {
			case TInst(cRef, _): classId(cRef.get());
			case _: null;
		}
	}

	function compileNew(e: TypedExpr, cRef: Ref<ClassType>, params: Array<Type>, args: Array<TypedExpr>): String {
		final c = cRef.get();
		if(c.isExtern) {
			if(c.constructor == null) return fail("the extern class " + classId(c) + " has no constructor", e.pos);
			final ctor = c.constructor.get();
			final fieldType = TypeTools.applyTypeParameters(ctor.type, c.params, params);
			final list = callArgs(args, fieldType, e.pos);
			final code = metaString(ctor.meta, ":nativeFunctionCode");
			if(code == null) {
				return refuse("creating the extern class " + classId(c), "its constructor has no @:nativeFunctionCode to tell how", e.pos);
			}
			return applyFunctionCode(code, null, list, params, e.pos);
		}
		switch(classId(c)) {
			case "String": return refuse("String", "a string is an object of the garbage collector", e.pos);
			case "Array": return refuse("Array", "an array is an object of the garbage collector, use haxe.ds.Vector for a fixed-size one", e.pos);
			case _:
		}
		if(c.isAbstract) return fail("the abstract class " + classId(c) + " cannot be created", e.pos);
		if(c.params.length > 0) {
			return refuse("the generic class " + classId(c), "type parameters are only supported by the types of the target itself (haxe.ds.Vector, burst.Ptr)", e.pos);
		}
		addModuleTypeForCompilation(TClassDecl(cRef));
		var list: Array<String> = [];
		final owner = c.constructor != null ? c : parentWithCtor(c);
		if(owner != null) {
			final ctor = owner.constructor.get();
			list = callArgs(withDefaults(ctor, owner, false, args), ctor.type, e.pos);
		}
		return classFull(c) + ".__new(__a" + [for(a in list) ", " + a].join("") + ")";
	}

	function binopCs(op: Binop, pos: Position): String {
		return switch(op) {
			case OpAdd: "+";
			case OpMult: "*";
			case OpDiv: "/";
			case OpSub: "-";
			case OpEq: "==";
			case OpNotEq: "!=";
			case OpGt: ">";
			case OpGte: ">=";
			case OpLt: "<";
			case OpLte: "<=";
			case OpAnd: "&";
			case OpOr: "|";
			case OpXor: "^";
			case OpBoolAnd: "&&";
			case OpBoolOr: "||";
			case OpShl: "<<";
			case OpShr: ">>";
			case OpMod: "%";
			case _: fail("this operator is not supported", pos);
		}
	}

	function isIntCs(cs: Null<String>): Bool {
		return cs != null && numericRank.exists(cs) && cs != "float" && cs != "double";
	}

	function compileBinop(e: TypedExpr, op: Binop, a: TypedExpr, b: TypedExpr): String {
		switch(op) {
			case OpAssign:
				return ce(a) + " = " + coerce(b, a.t);
			case OpAssignOp(inner): {
				final target = csType(a.t, a.pos);
				switch(inner) {
					case OpUShr:
						return ce(a) + " = (" + target + ")((uint)" + operand(a) + " >> " + operand(b) + ")";
					case _:
				}
				// `a op= b` in C# needs `b` to be of the type of `a`
				final value = coerceCs(operand(b), typeOrNull(b.t, b.pos), target);
				return ce(a) + " " + binopCs(inner, e.pos) + "= " + value;
			}
			case OpEq | OpNotEq: {
				// A vector is a value in C#: it is null when it points nowhere
				final aNull = isNullConst(a);
				final bNull = isNullConst(b);
				if(aNull != bNull) {
					final other = aNull ? b : a;
					final cs = typeOrNull(other.t, other.pos);
					final sign = op == OpEq ? "==" : "!=";
					if(cs != null && isVectorCs(cs)) {
						return operand(other) + ".ptr " + sign + " null";
					}
					return operand(other) + " " + sign + " null";
				}
			}
			case OpDiv: {
				// In Haxe the division of two integers gives a Float
				if(isIntCs(typeOrNull(a.t, a.pos)) && isIntCs(typeOrNull(b.t, b.pos))) {
					return "(double)" + operand(a) + " / " + operand(b);
				}
			}
			case OpUShr:
				return "(int)((uint)" + operand(a) + " >> " + operand(b) + ")";
			case OpInterval | OpArrow | OpIn | OpNullCoal:
				return fail("this operator is not supported", e.pos);
			case _:
		}
		return operand(a) + " " + binopCs(op, e.pos) + " " + operand(b);
	}

	// ----------------------------------------------------------------
	// Output

	static final HEADER = "// Generated by Reflaxe/Burst. Do not edit.\n#pragma warning disable\n\n";

	function allFields(c: BClass): Array<BField> {
		final chain: Array<BClass> = [];
		var cur: Null<BClass> = c;
		while(cur != null) {
			chain.unshift(cur);
			cur = cur.superId != null ? compiled.get(cur.superId) : null;
		}
		final result: Array<BField> = [];
		for(k in chain) for(f in k.fields) result.push(f);
		return result;
	}

	function isSubclassOf(c: BClass, parent: BClass): Bool {
		var cur: Null<BClass> = c;
		while(cur != null) {
			if(cur.id == parent.id) return true;
			cur = cur.superId != null ? compiled.get(cur.superId) : null;
		}
		return false;
	}

	function findImplementation(c: BClass, name: String): Null<BClass> {
		var cur: Null<BClass> = c;
		while(cur != null) {
			for(m in cur.methods) {
				if(!m.isStatic && m.name == name && m.body != null) return cur;
			}
			cur = cur.superId != null ? compiled.get(cur.superId) : null;
		}
		return null;
	}

	function signature(args: Array<BArg>, first: String): String {
		return first + [for(a in args) ", " + a.type + " " + a.name].join("");
	}

	function generateClass(c: BClass, typeIds: Map<String, Int>, concrete: Array<BClass>): String {
		final buf = new StringBuf();
		buf.add(HEADER);
		buf.add("namespace " + c.ns + "\n{\n");
		buf.add("\t[global::System.Runtime.InteropServices.StructLayout(global::System.Runtime.InteropServices.LayoutKind.Sequential)]\n");
		buf.add("\tpublic unsafe struct " + c.name + "\n\t{\n");

		if(typeIds.exists(c.id)) {
			buf.add("\t\tpublic const int __TypeId = " + typeIds.get(c.id) + ";\n\n");
		}
		for(k in c.constants) buf.add(k);
		if(c.constants.length > 0) buf.add("\n");

		// What every object starts with, then the fields of its parents,
		// then its own: a pointer to it reads as a pointer to any parent
		if(!c.isStaticOnly) {
			buf.add("\t\tpublic int __type;\n");
			buf.add("\t\tpublic " + RT + ".HxArena* __arena;\n");
			for(f in allFields(c)) {
				buf.add("\t\tpublic " + f.type + " " + f.name + ";\n");
			}
			buf.add("\n");
		}

		final self = c.full + "*";
		final arena = RT + ".HxArena* __a";

		if(c.ctor != null) {
			if(!c.isAbstract) {
				buf.add("\t\tpublic static " + self + " __new(" + signature(c.ctor.args, arena) + ")\n\t\t{\n");
				buf.add("\t\t\t" + self + " self = (" + self + ")" + RT + ".HxArena.Alloc(__a, sizeof(" + c.full + "));\n");
				buf.add("\t\t\tself->__type = __TypeId;\n");
				buf.add("\t\t\tself->__arena = __a;\n");
				buf.add("\t\t\t__ctor(self" + [for(a in c.ctor.args) ", " + a.name].join("") + ");\n");
				buf.add("\t\t\treturn self;\n\t\t}\n\n");
			}
			buf.add("\t\tpublic static void __ctor(" + signature(c.ctor.args, self + " self") + ")\n\t\t{\n");
			buf.add(withArena(c.ctor.body, false));
			buf.add("\t\t}\n\n");
		}

		for(m in c.methods) {
			if(m.body != null) {
				buf.add("\t\tpublic static " + m.ret + " " + m.name + "(" + signature(m.args, m.isStatic ? arena : self + " self") + ")\n\t\t{\n");
				buf.add(withArena(m.body, m.isStatic));
				buf.add("\t\t}\n\n");
			}
			if(m.isVirtualRoot) {
				buf.add("\t\tpublic static " + m.ret + " " + m.name + "__d(" + signature(m.args, self + " self") + ")\n\t\t{\n");
				buf.add("\t\t\tswitch (self->__type)\n\t\t\t{\n");
				final forward = [for(a in m.args) ", " + a.name].join("");
				final ret = m.ret == "void" ? "" : "return ";
				for(k in concrete) {
					if(!isSubclassOf(k, c)) continue;
					final impl = findImplementation(k, m.name);
					if(impl == null) continue;
					buf.add("\t\t\t\tcase " + k.full + ".__TypeId: " + ret + impl.full + "." + m.name + "((" + impl.full + "*)self" + forward + ");"
						+ (m.ret == "void" ? " return;" : "") + "\n");
				}
				buf.add("\t\t\t}\n");
				if(m.ret != "void") buf.add("\t\t\treturn default;\n");
				buf.add("\t\t}\n\n");
			}
		}

		buf.add("\t}\n}\n");
		return buf.toString();
	}

	static final arenaUse = ~/\b__a\b/;

	/**
		An instance method that allocates, or that calls a static method,
		takes the arena from its object.
	**/
	function withArena(body: String, isStatic: Bool): String {
		if(isStatic || !arenaUse.match(body)) return body;
		return "\t\t\t" + RT + ".HxArena* __a = self->__arena;\n" + body;
	}

	function generateEnum(e: BEnum): String {
		final buf = new StringBuf();
		buf.add(HEADER);
		buf.add("namespace " + e.ns + "\n{\n\tpublic enum " + e.name + " : int\n\t{\n");
		for(i in 0...e.options.length) {
			buf.add("\t\t" + e.options[i] + " = " + i + ",\n");
		}
		buf.add("\t}\n}\n");
		return buf.toString();
	}

	function filePath(ns: String, name: String): String {
		final rel = ns.substr(rootNamespace.length);
		final dir = rel.split(".").filter(p -> p.length > 0).map(p -> p.startsWith("@") ? p.substr(1) : p).join("/");
		final file = (name.startsWith("@") ? name.substr(1) : name) + ".cs";
		return dir.length > 0 ? dir + "/" + file : file;
	}

	public override function onCompileEnd() {
		// The number that tells the type of an object: stable for a given set of classes
		final concrete = compiledOrder.filter(c -> !c.isAbstract && !c.isStaticOnly);
		concrete.sort((a, b) -> a.id < b.id ? -1 : (a.id > b.id ? 1 : 0));
		final typeIds: Map<String, Int> = [];
		for(i in 0...concrete.length) typeIds.set(concrete[i].id, i + 1);

		for(c in compiledOrder) {
			setExtraFile(filePath(c.ns, c.name), generateClass(c, typeIds, concrete));
		}
		for(e in compiledEnums) {
			setExtraFile(filePath(e.ns, e.name), generateEnum(e));
		}

		copyRuntime();

		final asmdef = Context.definedValue("burst-asmdef");
		if(asmdef != null && asmdef.length > 0) {
			setExtraFile(asmdef + ".asmdef", haxe.Json.stringify({
				name: asmdef,
				rootNamespace: "",
				references: ["Unity.Burst", "Unity.Mathematics", "Unity.Collections"],
				includePlatforms: [],
				excludePlatforms: [],
				allowUnsafeCode: true,
				overrideReferences: false,
				precompiledReferences: [],
				autoReferenced: true,
				defineConstraints: [],
				versionDefines: [],
				noEngineReferences: false
			}, null, "    ") + "\n");
		}
	}

	/**
		The C# that the generated code relies on (arena, vector, math).
		Left out with `-D burst-no-runtime`, when another assembly of the
		project already has it.
	**/
	function copyRuntime() {
		if(Context.defined("burst-no-runtime")) return;
		final dir = Path.join([Path.directory(Context.resolvePath("burstcompiler/Compiler.hx")), "..", "..", "std", "burst", "_runtime"]);
		for(file in sys.FileSystem.readDirectory(dir)) {
			if(file.endsWith(".cs")) {
				setExtraFile("_Runtime/" + file, sys.io.File.getContent(Path.join([dir, file])));
			}
		}
	}
}

#end
