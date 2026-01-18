package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import cjcj.executor.types.{TypeContext, TypeManager, typeCheck as runTypeCheck}
import cjcj.executor.values.{collectTopLevelContext, Evaluator, Context, Value, HeapManager}
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class BonusGenericTests {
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
    func bonusGenericSample_typecheck_test() {
        resetGlobalState()
        let src = """
            class Box<T> {
                var value: T
                init(v: T) {
                    value = v
                }
            }

            abstract class Iterator<T> {
                func next(): ?T
                func map<R>(fn: (T) -> R): Iterator<R> {
                    MappedIterator(this, fn)
                }
            }

            class MappedIterator<T, R> <: Iterator<R> {
                let source: Iterator<T>
                let fn: (T) -> R
                init(source: Iterator<T>, fn: (T) -> R) {
                    this.source = source
                    this.fn = fn
                }
                func next(): ?R {
                    let v: ?T = source.next()
                    if (v.isSome()) {
                        Option<R>.Some(fn(v.getOrThrow()))
                    } else {
                        Option<R>.None
                    }
                }
            }

            class DummyInt64Iterator <: Iterator<Int64> {
                var current: Int64 = 0
                func next(): ?Int64 {
                    if (current < 5) {
                        let v: Int64 = current
                        current = current + 1
                        Option<Int64>.Some(v)
                    } else {
                        Option<Int64>.None
                    }
                }
            }

            func box<T>(v: T): Box<T> {
                Box(v)
            }

            main() {
                let it: Iterator<Any> = DummyInt64Iterator().map(box<Int64>)
                while (true) {
                    let v: ?Any = it.next()
                    if (v.isNone()) {
                        return 0
                    }
                    let bx: ?Box<Int64> = v.getOrThrow() as Box<Int64>
                    println(bx.getOrThrow().value)
                }
                panic("Unreachable")
            }
        """
        runTypeCheck(parseProgram(src))
        @Assert(true)
    }

    @TestCase
    func bonusGenericRuntime_erasure_test() {
        let src = """
            class Box<T> {
                var value: T
                init(v: T) { value = v }
            }
            func id<T>(x: T): T { x }
            main(){
                let b: Box<Int64> = Box<Int64>(id<Int64>(3))
                b.value
            }
        """
        @Assert(runMain(src).toValueString() == "3")
    }
}
