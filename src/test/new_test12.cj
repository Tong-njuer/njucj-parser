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
class RuntimeGcHeavyTests {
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
    func deepChainMultipleGc_test() {
        let src = """
            class Node {
                let v: Int64
                var next: ?Node
                init(v: Int64, n: ?Node) { this.v = v; this.next = n }
            }
            main(){
                var head: Node = Node(0, Option<Node>.None)
                var i: Int64 = 1
                while (i < 120) {
                    head = Node(i, Option<Node>.Some(head))
                    i = i + 1
                }
                gc()
                var old: ?Node = Option<Node>.Some(head)
                head = Node(999, Option<Node>.None)
                old = Option<Node>.None
                gc()
                head.v
            }
        """
        @Assert(runMain(src).toValueString() == "999")
    }

    @TestCase
    func localScopeReleaseAndGc_test() {
        let src = """
            class Node {
                let v: Int64
                var next: ?Node
                init(v: Int64, n: ?Node) { this.v = v; this.next = n }
            }
            main(){
                var holder: ?Node = Option<Node>.None
                let temp: Node = Node(1, Option<Node>.None)
                holder = Option<Node>.Some(temp)
                gc()
                holder = Option<Node>.None
                gc()
                1
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }

    @TestCase
    func repeatedGcNoCrash_test() {
        let src = """
            class A { let x: Int64 = 1 }
            main(){
                var i: Int64 = 0
                while (i < 5) {
                    let a: A = A()
                    gc()
                    i = i + 1
                }
                gc()
                1
            }
        """
        @Assert(runMain(src).toValueString() == "1")
    }
}
