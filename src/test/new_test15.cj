package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import cjcj.executor.types.{TypeContext, TypeManager, typeCheck as runTypeCheck}
import cjcj.executor.utils.{CjcjRuntimeErrorWithLocation, ErrorCode}
import cjcj.executor.values.{collectTopLevelContext, Evaluator, Context, Value, HeapManager}
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ErrorCodeStressTests {
    private func resetGlobalState(): Unit {
        TypeManager.resetForTests()
        TypeContext.resetForTests()
        Context.resetForTests()
        HeapManager.INSTANCE.resetForTests()
    }

    private func parseProgram(src: String): Program {
        let tokens = Scanner(src.toRuneArray()).scanTokens().toArray()
        let program = parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
        program.getOrThrow()
    }

    private func expectTypeCheckError(code: ErrorCode, src: String): Bool {
        try {
            resetGlobalState()
            runTypeCheck(parseProgram(src))
            false
        } catch (e: CjcjRuntimeErrorWithLocation) {
            e.code.toString() == code.toString()
        } catch (_: Exception) {
            false
        }
    }

    private func runMain(src: String): Value {
        resetGlobalState()
        let program = parseProgram(src)
        let (context, mainDecl) = collectTopLevelContext(program)
        let evaluator = Evaluator(Context(context, TypeContext.getContext(mainDecl)))
        evaluator.evalBody(mainDecl.block)
    }

    private func expectRuntimeError(code: ErrorCode, src: String): Bool {
        try {
            runMain(src)
            false
        } catch (e: CjcjRuntimeErrorWithLocation) {
            e.code.toString() == code.toString()
        } catch (_: Exception) {
            false
        }
    }

    @TestCase
    func ifTypeMismatch_test() {
        let src = """
            main(){ if (1) { 1 } else { 2 } }
        """
        @Assert(expectTypeCheckError(ErrorCode.IF_TYPE_MISMATCH, src))
    }

    @TestCase
    func whileTypeMismatch_test() {
        let src = """
            main(){ while (1) { 1 } }
        """
        @Assert(expectTypeCheckError(ErrorCode.WHILE_TYPE_MISMATCH, src))
    }

    @TestCase
    func assignTypeMismatch_test() {
        let src = """
            main(){ var x: Int64 = 1; x = true }
        """
        @Assert(expectTypeCheckError(ErrorCode.ASSIGN_TYPE_MISMATCH, src))
    }

    @TestCase
    func calleeNotFunction_test() {
        let src = """
            main(){ let x: Int64 = 1; x(1) }
        """
        @Assert(expectTypeCheckError(ErrorCode.CALLEE_NOT_FUNCTION, src))
    }

    @TestCase
    func callArgCountMismatch_test() {
        let src = """
            func f(a: Int64): Int64 { a }
            main(){ f(1, 2) }
        """
        @Assert(expectTypeCheckError(ErrorCode.CALL_ARG_COUNT_MISMATCH, src))
    }

    @TestCase
    func callArgTypeMismatch_test() {
        let src = """
            func f(a: Int64): Int64 { a }
            main(){ f(true) }
        """
        @Assert(expectTypeCheckError(ErrorCode.CALL_ARG_TYPE_MISMATCH, src))
    }

    @TestCase
    func funcReturnTypeMismatch_test() {
        let src = """
            func f(): Int64 { true }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.FUNC_RETURN_TYPE_MISMATCH, src))
    }

    @TestCase
    func undefinedVar_test() {
        let src = """
            main(){ x }
        """
        @Assert(expectTypeCheckError(ErrorCode.UNDEFINED_VAR, src))
    }

    @TestCase
    func assignImmutVar_test() {
        let src = """
            main(){ let x: Int64 = 1; x = 2 }
        """
        @Assert(expectTypeCheckError(ErrorCode.ASSIGN_IMMUT_DECL, src))
    }

    @TestCase
    func breakOutsideLoop_test() {
        let src = """
            main(){ break }
        """
        @Assert(expectTypeCheckError(ErrorCode.BREAK_OUTSIDE_LOOP, src))
    }

    @TestCase
    func optionIsNoneRuntime_test() {
        let src = """
            main(){ let o: ?Int64 = Option<Int64>.None; o.getOrThrow() }
        """
        @Assert(expectRuntimeError(ErrorCode.OPTION_IS_NONE, src))
    }

    @TestCase
    func divByZeroRuntime_test() {
        let src = """
            main(){ 1 / 0 }
        """
        @Assert(expectRuntimeError(ErrorCode.DIV_BY_ZERO, src))
    }

    @TestCase
    func addOverflowRuntime_test() {
        let src = """
            main(){ 9223372036854775807 + 1 }
        """
        @Assert(expectRuntimeError(ErrorCode.ADD_OVERFLOW, src))
    }

    @TestCase
    func subOverflowRuntime_test() {
        let src = """
            main(){
                let x: Int64 = 0 - 9223372036854775807 - 1
                x - 1
            }
        """
        @Assert(expectRuntimeError(ErrorCode.SUB_OVERFLOW, src))
    }

    @TestCase
    func mulOverflowRuntime_test() {
        let src = """
            main(){ 3037000500 * 3037000500 }
        """
        @Assert(expectRuntimeError(ErrorCode.MUL_OVERFLOW, src))
    }

    @TestCase
    func negOverflowRuntime_test() {
        let src = """
            main(){
                let x: Int64 = 0 - 9223372036854775807 - 1
                -x
            }
        """
        @Assert(expectRuntimeError(ErrorCode.NEG_OVERFLOW, src))
    }

    @TestCase
    func expOverflowRuntime_test() {
        let src = """
            main(){ 2 ** 63 }
        """
        @Assert(expectRuntimeError(ErrorCode.EXP_OVERFLOW, src))
    }

    @TestCase
    func expNegativePowerRuntime_test() {
        let src = """
            main(){ 2 ** -1 }
        """
        @Assert(expectRuntimeError(ErrorCode.EXP_NEGATIVE_POWER, src))
    }
}
