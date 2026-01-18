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
class OopRuntimeAndGcTests {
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
    func superTypeNotExtensible_test() {
        let src = """
            class A { }
            class B <: A { }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.SUPER_TYPE_NOT_EXTENSIBLE, src))
    }

    @TestCase
    func misplacedSuperclass_test() {
        let src = """
            open class A { }
            interface I { func f(): Int64 }
            class B <: I & A { func f(): Int64 { 1 } }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.MISPLACED_SUPERCLASS, src))
    }

    @TestCase
    func duplicatedInheritedMember_test() {
        let src = """
            open class A { let x: Int64 = 1 }
            class B <: A { let x: Int64 = 2 }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.DUPLICATED_DEF, src))
    }

    @TestCase
    func unimplementedAbstractMember_test() {
        let src = """
            interface I { func f(): Int64 }
            class C <: I { }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.UNIMPLEMENTED_ABSTRACT_MEMBER, src))
    }

    @TestCase
    func notOverriding_test() {
        let src = """
            open class A { open func f(x: Int64): Int64 { 1 } }
            class B <: A { func f(x: Bool): Int64 { 1 } }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.NOT_OVERRIDING, src))
    }

    @TestCase
    func cannotOverrideNonOpen_test() {
        let src = """
            open class A { func f(): Int64 { 1 } }
            class B <: A { override func f(): Int64 { 2 } }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.CANNOT_OVERRIDE, src))
    }

    @TestCase
    func inheritedFuncTypeConflict_test() {
        let src = """
            interface A { func f(x: Int64): Int64 }
            interface B { func f(x: Bool): Int64 }
            class C <: A & B { }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.INHERITED_FUNC_TYPE_CONFLICT, src))
    }

    @TestCase
    func inheritedFuncMultipleImplementation_test() {
        let src = """
            interface A { func f(): Int64 { 1 } }
            interface B { func f(): Int64 { 2 } }
            class C <: A & B { }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.INHERITED_FUNC_MULTIPLE_IMPLEMENTATION, src))
    }

    @TestCase
    func superNotInitialized_test() {
        let src = """
            open class A { init(x: Int64) { } }
            class B <: A { init() { } }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.SUPER_NOT_INITIALIZED, src))
    }

    @TestCase
    func misplacedSuperInitCall_test() {
        let src = """
            open class A { init(x: Int64) { } }
            class B <: A {
                init() {
                    let t: Int64 = 1
                    super(1)
                }
            }
            main(){ 1 }
        """
        @Assert(expectTypeCheckError(ErrorCode.MISPLACED_SUPER_INIT_CALL, src))
    }

    @TestCase
    func thisOutsideClass_test() {
        let src = """
            main(){ this }
        """
        @Assert(expectTypeCheckError(ErrorCode.THIS_SUPER_OUTSIDE_CLASS, src))
    }

    @TestCase
    func dynamicDispatch_test() {
        let src = """
            open class A { open func f(): Int64 { 1 } }
            class B <: A { override func f(): Int64 { 2 } }
            main(){
                let a: A = B()
                a.f()
            }
        """
        @Assert(runMain(src).toValueString() == "2")
    }

    @TestCase
    func superCallDispatch_test() {
        let src = """
            open class A { open func f(): Int64 { 1 } }
            class B <: A { override func f(): Int64 { super.f() + 1 } }
            main(){ B().f() }
        """
        @Assert(runMain(src).toValueString() == "2")
    }

    @TestCase
    func isAsRuntime_test() {
        let src = """
            main(){
                let a: Any = 1
                let b: ?Int64 = a as Int64
                if (a is Int64) { b.getOrThrow() } else { 0 }
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }

    @TestCase
    func panicRuntime_test() {
        let src = """
            main(){ panic("boom") }
        """
        @Assert(expectRuntimeError(ErrorCode.RUNTIME_PANIC, src))
    }

    @TestCase
    func refEqRuntime_test() {
        let src = """
            class A { }
            main(){
                let x: A = A()
                let y: A = x
                let z: A = A()
                if (refEq(x, y)) {
                    if (refEq(x, z)) { 2 } else { 1 }
                } else { 3 }
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }

    @TestCase
    func gcBuiltin_test() {
        let src = """
            class A { let x: Int64 = 1 }
            main(){
                let a: A = A()
                let b: A = A()
                gc()
                1
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }

    @TestCase
    func memberNotInitializedAfterInit_test() {
        let src = """
            class A {
                var x: Int64
                init() { }
            }
            main(){ A() }
        """
        @Assert(expectRuntimeError(ErrorCode.MEMBER_NOT_INITIALIZED_AFTER_INIT, src))
    }

    @TestCase
    func initAbstractClass_test() {
        let src = """
            abstract class A { }
            main(){ A() }
        """
        @Assert(expectRuntimeError(ErrorCode.INIT_ABSTRACT_CLASS, src))
    }
}
