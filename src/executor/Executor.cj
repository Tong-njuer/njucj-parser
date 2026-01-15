package cjcj.executor

import cjcj.executor.types.TypeContext
import cjcj.executor.types.typeCheck as runTypeCheck
import cjcj.executor.values.{Context, Evaluator, collectTopLevelContext}
import cjcj.executor.utils.CjcjRuntimeErrorWithLocation
import cjcj.visitor.Program

public class Executor {
    private func lab2Funcs(program: Program): Int64 {
        try {
            let (context, mainDecl) = collectTopLevelContext(program)
            let evaluator = Evaluator(Context(context, TypeContext.getContext(mainDecl)))
            let val = evaluator.evalBody(mainDecl.block)
            println(val.toValueString())
            0
        } catch (e: CjcjRuntimeErrorWithLocation) {
            eprintln(e)
            // e.printStackTrace()
            1
        } catch (e: Exception) {
            eprintln("!!!unhandled exception!!!")
            e.printStackTrace()
            1
        }
    }

    public func execute(program: Program): Int64 {
        lab2Funcs(program)
    }

    public func typeCheck(program: Program): Int64 {
        try {
            runTypeCheck(program)
            0
        } catch (e: CjcjRuntimeErrorWithLocation) {
            eprintln(e)
            // e.printStackTrace()
            1
        } catch (e: Exception) {
            eprintln("!!!unhandled exception!!!")
            e.printStackTrace()
            1
        }
    }
}
