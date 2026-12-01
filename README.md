# Reflaxe/Burst

A Haxe target that writes C# the [Burst](https://docs.unity3d.com/Packages/com.unity.burst@latest) compiler of Unity accepts: unmanaged structs reached through pointers, static methods, and no object of the garbage collector.

It is built with [Reflaxe](https://github.com/SomeRanDev/reflaxe). It does not replace the C# target of Haxe: it compiles the part of a program that must run without the managed runtime, such as audio processing on the audio thread.

## What the generated code looks like

| Haxe | C# |
|---|---|
| class | `unsafe struct`, always handled through a pointer |
| instance method | static method that takes the pointer first |
| inheritance | the fields of the parent come first in the struct of the child |
| redefined or abstract method | a generated function picks the implementation from the type stored in the object |
| `Int`, `Float`, `Single`, `Bool` | `int`, `double`, `float`, `bool` |
| `haxe.ds.Vector<T>` | `HxVector<T>`, a pointer and a length |
| `burst.Ptr<T>` | `T*` |
| enum without arguments | C# `enum` |
| `Math` | `System.Math`, which Burst knows |
| `untyped __burst__("...")` | C# written as it is |

## Memory

There is no garbage collector and nothing is reference counted. Every object lives in an arena:

- the code that calls into the generated code creates an arena (`HxArena.Create()`) and gives it to the static method it calls;
- everything that method creates, directly or not, is allocated in that arena;
- the arena is given back at once with `HxArena.Destroy()`.

Memory that an object stops using is therefore only returned when its arena is destroyed.

## What is refused

Anything that needs the garbage collector is refused at compile time, with an error at its Haxe position: `String`, `Array`, `Map`, `Dynamic`, anonymous structures, function values and closures, interfaces, enums with arguments, exceptions, `trace`, static variables that are not constants, generic classes, `Null<Int>` and `Null<Float>`.

## Use

```hxml
-cp path/to/reflaxe/src
path/to/reflaxe/extraParams.hxml
-cp path/to/reflaxe.Burst/std
-cp path/to/reflaxe.Burst/std/burst/_std
-cp path/to/reflaxe.Burst/src
path/to/reflaxe.Burst/extraParams.hxml
-D burst-output=out
-D burst-namespace=MyGame.Native
MyEntryClass
```

Only what is reachable from a class marked `@:keep` is compiled.

Defines:

- `burst-output`: the directory the C# is written to;
- `burst-namespace`: the root namespace of the generated code (`HxBurst` by default);
- `burst-asmdef=Name`: also write a Unity assembly definition that allows unsafe code and references Burst;
- `burst-no-runtime`: do not write the runtime files (`_Runtime/`), when another assembly already has them.

## Tests

```
haxe test/Test.hxml
```

Each test is checked three ways: its C# against the expected output, its results when built and run with .NET against the same program run by the interpreter of Haxe, and, with `BURST_UNITY_EDITOR` set to a Unity editor executable, its results when compiled by Burst in that editor.
