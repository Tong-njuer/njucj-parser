package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import cjcj.executor.types.{TypeContext, TypeManager, typeCheck as runTypeCheck}
import cjcj.executor.utils.{CjcjRuntimeErrorWithLocation, ErrorCode}
import cjcj.executor.values.{Context, HeapManager}
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class SuperInitComplexTests {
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

    @TestCase
    func superInitChain_notAllowed_test() {
        let src = """
            open class A { init(a: Int64){ } }
            open class B <: A { init(b: Int64){ super(b) } }
            class C <: B { init(c: Int64){ super(c) } }
            main(){ C(1); 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.CANNOT_OVERRIDE, src))
    }

    @TestCase
    func implicitSuperInit_notAllowed_test() {
        let src = """
            open class A { init(){ } }
            class B <: A { init(x: Int64){ } }
            main(){ B(1); 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.NOT_OVERRIDING, src))
    }

    @TestCase
    func superInitMissing_error_test() {
        let src = """
            open class A { init(x: Int64){ } }
            class B <: A { }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.SUPER_NOT_INITIALIZED, src))
    }
}
