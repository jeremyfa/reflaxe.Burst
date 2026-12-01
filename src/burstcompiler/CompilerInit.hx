package burstcompiler;

#if (macro || burst_runtime)

import reflaxe.ReflectCompiler;
import reflaxe.preprocessors.ExpressionPreprocessor;

class CompilerInit {
	public static function Start() {
		#if !eval
		Sys.println("CompilerInit.Start can only be called from a macro context.");
		return;
		#end

		#if (haxe_ver < "4.3.0")
		Sys.println("Reflaxe/Burst requires Haxe version 4.3.0 or greater.");
		return;
		#end

		ReflectCompiler.AddCompiler(new Compiler(), {
			expressionPreprocessors: [
				SanitizeEverythingIsExpression({}),
				// C# refuses a local that hides another one of an enclosing scope
				PreventRepeatVariables({}),
				RemovePureExpressions,
				RemoveSingleExpressionBlocks,
				RemoveConstantBoolIfs,
				RemoveUnnecessaryBlocks,
				// Left out: RemoveReassignedVariableDeclarations,
				// RemoveLocalVariableAliases and MarkUnusedVariables. They
				// only tidy the output, and the last one fails on a local
				// that a constructor declares before calling its parent.
			],
			fileOutputExtension: ".cs",
			outputDirDefineName: "burst-output",
			fileOutputType: FilePerClass,
			reservedVarNames: Keywords.reserved(),
			targetCodeInjectionName: "__burst__",
			manualDCE: true,
			ignoreExterns: true,
			trackClassHierarchy: true
		});
	}
}

#end
