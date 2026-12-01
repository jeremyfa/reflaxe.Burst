package;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

using StringTools;

/**
	Runs the tests of Reflaxe/Burst. From the root of the repository:

		haxe test/Test.hxml [options] [test=Name ...]

	Each folder of `test/tests` is a test with a `Main.hx`:

	- compiled to C#, its output is compared with `intended/` (level 1);
	- the C# is built and run with .NET, and what it gives is compared with
	  the same program run by the interpreter of Haxe (level 2);
	- with `unity`, or `BURST_UNITY_EDITOR` set to a Unity editor executable,
	  the C# is compiled by Burst in that editor, run, and compared the same
	  way (level 3).

	A test with an `error.txt` must be refused by the compiler, with a
	message that contains each line of that file.

	Options: `update-intended` (write `intended/` from the current output),
	`no-dotnet` (level 1 only), `unity` (level 3).
**/
class TestRunner {
	static var root: String = "";
	static var haxeCmd: String = "haxe";
	static var failures: Array<String> = [];

	static function main() {
		root = Path.directory(Sys.programPath());
		if(!FileSystem.exists(Path.join([root, "tests"]))) root = Path.join([Sys.getCwd(), "test"]);
		final envHaxe = Sys.getEnv("HAXE");
		if(envHaxe != null && envHaxe.length > 0) haxeCmd = envHaxe;

		final args = Sys.args();
		final updateIntended = args.contains("update-intended");
		final noDotnet = args.contains("no-dotnet");
		final unityEditor = Sys.getEnv("BURST_UNITY_EDITOR");
		final withUnity = args.contains("unity") || (unityEditor != null && unityEditor.length > 0);
		final only = [for(a in args) if(a.startsWith("test=")) a.substr(5)];

		final testsDir = Path.join([root, "tests"]);
		final names = [for(n in FileSystem.readDirectory(testsDir)) if(FileSystem.isDirectory(Path.join([testsDir, n])) && (only.length == 0 || only.contains(n))) n];
		names.sort(Reflect.compare);

		final runnable: Array<String> = [];
		final expected: Map<String, Array<String>> = [];

		for(name in names) {
			final dir = Path.join([testsDir, name]);
			final out = Path.join([root, "_build", "gen", name]);
			final errorFile = Path.join([dir, "error.txt"]);
			final expectError = FileSystem.exists(errorFile);

			final burst = run(haxeCmd, ["Burst.hxml", "-cp", Path.join(["tests", name]), "-D", "burst-namespace=T_" + name, "-D", "burst-output=" + out], root);

			if(expectError) {
				if(burst.code == 0) {
					fail(name, "was compiled, but it must be refused");
					continue;
				}
				var ok = true;
				for(line in File.getContent(errorFile).split("\n")) {
					final wanted = line.trim();
					if(wanted.length > 0 && burst.err.indexOf(wanted) == -1) {
						fail(name, "the error does not contain: " + wanted + "\n" + burst.err);
						ok = false;
					}
				}
				if(ok) Sys.println("ok    " + name + " (refused)");
				continue;
			}

			if(burst.code != 0) {
				fail(name, "does not compile:\n" + burst.err);
				continue;
			}

			// Level 1
			final intended = Path.join([dir, "intended"]);
			final files = generatedFiles(out);
			if(updateIntended) {
				for(f in files) {
					final target = Path.join([intended, f]);
					FileSystem.createDirectory(Path.directory(target));
					File.saveContent(target, File.getContent(Path.join([out, f])));
				}
				for(f in listFiles(intended, "")) {
					if(!files.contains(f)) Sys.println("note  " + name + ": intended/" + f + " is not generated anymore, delete it");
				}
			}
			else {
				var same = FileSystem.exists(intended);
				if(!same) fail(name, "has no intended output (run with update-intended)");
				else {
					final wanted = listFiles(intended, "");
					for(f in files) {
						final a = File.getContent(Path.join([out, f]));
						final ip = Path.join([intended, f]);
						if(!FileSystem.exists(ip) || File.getContent(ip) != a) {
							fail(name, "output differs from intended: " + f);
							same = false;
						}
					}
					for(f in wanted) if(!files.contains(f)) {
						fail(name, "intended file is not generated: " + f);
						same = false;
					}
				}
			}

			// What the interpreter of Haxe gives
			final interp = run(haxeCmd, ["-cp", "lib", "-cp", Path.join(["tests", name]), "-main", "Run", "--interp"], root);
			if(interp.code != 0) {
				fail(name, "does not run in the interpreter:\n" + interp.err);
				continue;
			}
			expected.set(name, [for(l in interp.out.split("\n")) if(l.trim().length > 0) l.trim()]);
			runnable.push(name);
		}

		if(!noDotnet && runnable.length > 0) {
			final results = runDotnet(runnable);
			if(results != null) compare("dotnet", runnable, expected, results);
		}

		if(withUnity && runnable.length > 0) {
			final results = runUnity(runnable, unityEditor);
			if(results != null) compare("burst", runnable, expected, results);
		}

		Sys.println("");
		if(failures.length > 0) {
			Sys.println(failures.length + " failure(s)");
			Sys.exit(1);
		}
		Sys.println("All tests passed (" + names.length + ")");
	}

	static function fail(name: String, message: String) {
		failures.push(name);
		Sys.println("FAIL  " + name + ": " + message);
	}

	static function run(cmd: String, args: Array<String>, cwd: String): { code: Int, out: String, err: String } {
		final previous = Sys.getCwd();
		Sys.setCwd(cwd);
		final p = new Process(cmd, args);
		final out = p.stdout.readAll().toString();
		final err = p.stderr.readAll().toString();
		final code = p.exitCode();
		p.close();
		Sys.setCwd(previous);
		return { code: code, out: out, err: err };
	}

	static function listFiles(dir: String, rel: String): Array<String> {
		final result: Array<String> = [];
		if(!FileSystem.exists(dir)) return result;
		for(n in FileSystem.readDirectory(dir)) {
			final full = Path.join([dir, n]);
			final r = rel.length > 0 ? rel + "/" + n : n;
			if(FileSystem.isDirectory(full)) {
				for(f in listFiles(full, r)) result.push(f);
			}
			else if(n != ".DS_Store") result.push(r);
		}
		result.sort(Reflect.compare);
		return result;
	}

	static function generatedFiles(out: String): Array<String> {
		final list: { filesGenerated: Array<String> } = haxe.Json.parse(File.getContent(Path.join([out, "_GeneratedFiles.json"])));
		final result = [for(f in list.filesGenerated) f];
		result.sort(Reflect.compare);
		return result;
	}

	static function parse(s: String): Float {
		return switch(s.toLowerCase()) {
			case "nan": Math.NaN;
			case "infinity" | "inf" | "∞": Math.POSITIVE_INFINITY;
			case "-infinity" | "-inf" | "-∞" | "neg_infinity": Math.NEGATIVE_INFINITY;
			case _: Std.parseFloat(s);
		}
	}

	static function compare(level: String, names: Array<String>, expected: Map<String, Array<String>>, results: Map<String, Array<String>>) {
		for(name in names) {
			final want = expected.get(name);
			final got = results.get(name);
			if(got == null) {
				fail(name, level + ": no result");
				continue;
			}
			if(got.length != want.length) {
				fail(name, level + ": " + got.length + " values, " + want.length + " expected");
				continue;
			}
			var ok = true;
			for(i in 0...want.length) {
				final a = parse(want[i]);
				final b = parse(got[i]);
				final same = (Math.isNaN(a) && Math.isNaN(b)) || a == b || Math.abs(a - b) <= 1e-9 * Math.max(1.0, Math.max(Math.abs(a), Math.abs(b)));
				if(!same) {
					fail(name, level + ": value " + i + " is " + got[i] + ", expected " + want[i]);
					ok = false;
					break;
				}
			}
			if(ok) Sys.println("ok    " + name + " (" + level + ", " + want.length + " values)");
		}
	}

	static function readResults(text: String): Map<String, Array<String>> {
		final results: Map<String, Array<String>> = [];
		var current: Null<Array<String>> = null;
		for(line in text.split("\n")) {
			final l = line.trim();
			if(l.startsWith("== ")) {
				current = [];
				results.set(l.substr(3), current);
			}
			else if(l.length > 0 && current != null) current.push(l);
		}
		return results;
	}

	// ------------------------------------------------------------
	// Level 2: plain .NET

	static function runDotnet(names: Array<String>): Null<Map<String, Array<String>>> {
		final dir = Path.join([root, "_build", "dotnet"]);
		FileSystem.createDirectory(dir);

		final program = new StringBuf();
		program.add("using System;\nusing System.Globalization;\nusing Reflaxe.Burst;\n\n");
		program.add("unsafe static class Program\n{\n\tstatic int Main()\n\t{\n");
		program.add("\t\tdouble* buf = (double*)HxMem.Alloc(8 * 65536);\n");
		for(name in names) {
			program.add("\t\t{\n\t\t\tHxArena* arena = HxArena.Create();\n");
			program.add("\t\t\tint n = global::T_" + name + ".Main.run(arena, buf);\n");
			program.add("\t\t\tConsole.WriteLine(\"== " + name + "\");\n");
			program.add("\t\t\tfor (int i = 0; i < n; i++) Console.WriteLine(buf[i].ToString(\"R\", CultureInfo.InvariantCulture));\n");
			program.add("\t\t\tHxArena.Destroy(arena);\n\t\t}\n");
		}
		program.add("\t\treturn 0;\n\t}\n}\n");
		saveIfChanged(Path.join([dir, "Program.cs"]), program.toString());

		final includes = [for(name in names) "    <Compile Include=\"../gen/" + name + "/**/*.cs\" />\n"].join("");
		saveIfChanged(Path.join([dir, "Tests.csproj"]), '<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net8.0</TargetFramework>
    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>
    <Nullable>disable</Nullable>
    <EnableDefaultCompileItems>false</EnableDefaultCompileItems>
    <TreatWarningsAsErrors>false</TreatWarningsAsErrors>
    <InvariantGlobalization>true</InvariantGlobalization>
  </PropertyGroup>
  <ItemGroup>
    <Compile Include="Program.cs" />
    <Compile Include="../../../std/burst/_runtime/*.cs" />
' + includes + '  </ItemGroup>
</Project>
');

		// No build server: one left running would keep our pipes open
		final build = run("dotnet", ["build", Path.join([dir, "Tests.csproj"]), "-v", "q", "--nologo", "--disable-build-servers",
			"-p:UseSharedCompilation=false", "-o", Path.join([dir, "bin"])], dir);
		if(build.code != 0) {
			fail("dotnet", "the generated C# does not build:\n" + build.out + build.err);
			return null;
		}
		final result = run("dotnet", [Path.join([dir, "bin", "Tests.dll"])], dir);
		if(result.code != 0) {
			fail("dotnet", "the generated C# does not run:\n" + result.out + result.err);
			return null;
		}
		return readResults(result.out);
	}

	static function saveIfChanged(path: String, content: String) {
		if(!FileSystem.exists(path) || File.getContent(path) != content) File.saveContent(path, content);
	}

	// ------------------------------------------------------------
	// Level 3: Burst, in a Unity editor run in batch mode

	static function runUnity(names: Array<String>, editor: Null<String>): Null<Map<String, Array<String>>> {
		if(editor == null || editor.length == 0) {
			fail("unity", "set BURST_UNITY_EDITOR to the path of a Unity editor executable");
			return null;
		}
		final project = Path.join([root, "unity"]);
		final generated = Path.join([project, "Assets", "Generated"]);

		// The generated C# of every test, and one Burst entry point per test
		for(name in names) {
			final out = Path.join([root, "_build", "gen", name]);
			for(f in generatedFiles(out)) {
				final target = Path.join([generated, name, f]);
				FileSystem.createDirectory(Path.directory(target));
				saveIfChanged(target, File.getContent(Path.join([out, f])));
			}
		}
		final runtime = Path.join([root, "..", "std", "burst", "_runtime"]);
		for(f in FileSystem.readDirectory(runtime)) {
			if(f.endsWith(".cs")) {
				FileSystem.createDirectory(Path.join([generated, "_Runtime"]));
				saveIfChanged(Path.join([generated, "_Runtime", f]), File.getContent(Path.join([runtime, f])));
			}
		}

		final entries = new StringBuf();
		entries.add("// Generated by the test runner of Reflaxe/Burst.\nusing Unity.Burst;\nusing Reflaxe.Burst;\n\n");
		entries.add("[BurstCompile(CompileSynchronously = true)]\npublic static unsafe class BurstTestEntries\n{\n");
		entries.add("\tpublic static readonly string[] Names = new string[] { " + [for(n in names) '"' + n + '"'].join(", ") + " };\n\n");
		entries.add("\t[BurstDiscard]\n\tstatic void MarkManaged(int* managed) { *managed = 1; }\n\n");
		for(name in names) {
			entries.add("\t[BurstCompile(CompileSynchronously = true)]\n");
			entries.add("\tpublic static int Run_" + name + "(HxArena* arena, double* buf, int* managed)\n\t{\n");
			entries.add("\t\tMarkManaged(managed);\n");
			entries.add("\t\treturn global::T_" + name + ".Main.run(arena, buf);\n\t}\n\n");
		}
		entries.add("\tpublic static int Run(int index, HxArena* arena, double* buf, int* managed)\n\t{\n\t\tswitch (index)\n\t\t{\n");
		for(i in 0...names.length) {
			entries.add("\t\t\tcase " + i + ": return Run_" + names[i] + "(arena, buf, managed);\n");
		}
		entries.add("\t\t}\n\t\treturn 0;\n\t}\n}\n");
		saveIfChanged(Path.join([generated, "BurstTestEntries.cs"]), entries.toString());

		final resultFile = Path.join([project, "burst-results.txt"]);
		if(FileSystem.exists(resultFile)) FileSystem.deleteFile(resultFile);
		final log = Path.join([root, "_build", "unity.log"]);
		final result = run(editor, ["-batchmode", "-nographics", "-quit", "-projectPath", project, "-executeMethod", "BurstTestRunner.Run", "-logFile", log], root);
		if(!FileSystem.exists(resultFile)) {
			fail("unity", "the editor gave no result (exit " + result.code + "), see " + log);
			return null;
		}
		final text = File.getContent(resultFile);
		for(line in text.split("\n")) {
			if(line.startsWith("!! ")) fail("unity", line.substr(3));
		}
		return readResults(text);
	}
}
