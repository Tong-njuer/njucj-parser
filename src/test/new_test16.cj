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
class ExtremeRuntimeStressTests {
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
    func deeperChainHighGcFrequency_test() {
        let src = """
            class Node {
                let v: Int64
                var next: ?Node
                init(v: Int64, n: ?Node) { this.v = v; this.next = n }
            }
            main(){
                var head: Node = Node(0, Option<Node>.None)
                var i: Int64 = 1
                while (i < 300) {
                    head = Node(i, Option<Node>.Some(head))
                    if (i % 3 == 0) { gc() }
                    i = i + 1
                }
                gc()
                head.v
            }
        """
        @Assert(runMain(src).toValueString() == "299")
    }

    @TestCase
    func complexPolymorphismGraph_test() {
        let src = """
            open class Base { open func val(): Int64 { 0 } }
            open class A <: Base { open override func val(): Int64 { 1 } }
            class B <: Base { override func val(): Int64 { 2 } }
            class C <: A { override func val(): Int64 { super.val() + 2 } }

            main(){
                var total: Int64 = 0
                var i: Int64 = 0
                var cur: Base = A()
                while (i < 12) {
                    if (i % 3 == 0) { cur = B() }
                    else { cur = C() }
                    if (cur is C) {
                        let o: ?C = cur as C
                        total = total + o.getOrThrow().val()
                    } else {
                        total = total + cur.val()
                    }
                    gc()
                    i = i + 1
                }
                total
            }
        """
        @Assert(runMain(src).toValueString() == "32")
    }
}
