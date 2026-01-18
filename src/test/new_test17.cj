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
class RuntimeGcExtremeTests {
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
    func deepBranchingGraph_gcExtreme_test() {
        let src = """
            class Node {
                var next: ?Node
                var skip: ?Node
                init(n: ?Node, s: ?Node) { next = n; skip = s }
            }
            main(){
                var head: Node = Node(Option<Node>.None, Option<Node>.None)
                var i: Int64 = 1
                while (i < 700) {
                    let skip: ?Node = if (head.next.isSome()) { head.next } else { Option<Node>.Some(head) }
                    head = Node(Option<Node>.Some(head), skip)
                    if (i % 7 == 0) { gc() }
                    i = i + 1
                }
                var branch: Node = head
                var j: Int64 = 0
                while (j < 200) {
                    branch = Node(Option<Node>.Some(branch), Option<Node>.Some(head))
                    if (j % 5 == 0) { gc() }
                    j = j + 1
                }
                gc()
                i + j
            }
        """
        @Assert(runMain(src).toValueString() == "900")
    }
}
