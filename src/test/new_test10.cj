package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import cjcj.executor.types.{TypeContext, TypeManager}
import cjcj.executor.values.{collectTopLevelContext, Evaluator, Context, Value, HeapManager}
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class RuntimeIntegrationTests {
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

    private func runMain(src: String): Value {
        resetGlobalState()
        let program = parseProgram(src)
        let (context, mainDecl) = collectTopLevelContext(program)
        let evaluator = Evaluator(Context(context, TypeContext.getContext(mainDecl)))
        evaluator.evalBody(mainDecl.block)
    }

    @TestCase
    func gcStress_test() {
        let src = """
            class Node {
                let value: Int64
                var next: ?Node
                init(v: Int64, n: ?Node) {
                    value = v
                    next = n
                }
            }
            main(){
                var head: Node = Node(0, Option<Node>.None)
                var i: Int64 = 0
                while (i < 50) {
                    head = Node(i, Option<Node>.Some(head))
                    i = i + 1
                }
                gc()
                head.value
            }
        """
        @Assert(runMain(src).toValueString() == "49")
    }

    @TestCase
    func interfaceDispatch_test() {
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
    func refEqAfterGc_test() {
        let src = """
            class A { let x: Int64 = 1 }
            main(){
                let a: A = A()
                let b: A = a
                gc()
                if (refEq(a, b)) { 1 } else { 0 }
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }

    @TestCase
    func oopGcIntegration_test() {
        let src = """
            open class Base { open func v(): Int64 { 1 } }
            class Box <: Base {
                let x: Int64
                init(x: Int64) { this.x = x }
                override func v(): Int64 { x }
            }
            main(){
                let b: Base = Box(7)
                gc()
                if (b is Box) { b.v() } else { 0 }
            }
        """
        @Assert(runMain(src).toValueString() == "7")
    }

    @TestCase
    func optionIsAsLoop_test() {
        let src = """
            class A { let x: Int64 = 3 }
            main(){
                let a: Any = A()
                var sum: Int64 = 0
                var i: Int64 = 0
                while (i < 3) {
                    let o: ?A = a as A
                    if (o.isSome()) {
                        sum = sum + o.getOrThrow().x
                    }
                    i = i + 1
                }
                sum
            }
        """
        @Assert(runMain(src).toValueString() == "9")
    }
}
