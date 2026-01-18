package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserBonusGenericSamplesTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func bonusSampleProgram_parse_test() {
        let test = """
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
                    let v = source.next()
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
                        let v = current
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
                let it = DummyInt64Iterator().map(box<Int64>)
                while (true) {
                    let v = it.next()
                    if (v.isNone()) {
                        return 0
                    }
                    println(v.getOrThrow().value)
                }
                panic("Unreachable")
            }
        """

        @Assert(parse(test).isSome())
    }

    @TestCase
    func nestedGenericTypes_parse_test() {
        let test = """
            class Pair<A, B> {
                let a: A
                let b: B
                init(a: A, b: B) { this.a = a; this.b = b }
            }
            func make<A, B>(a: A, b: B): Pair<A, B> { Pair(a, b) }
            main(){
                let p: Pair<Pair<Int64, Bool>, Pair<String, Int64>> =
                    make<Pair<Int64, Bool>, Pair<String, Int64>>(
                        Pair<Int64, Bool>(1, true),
                        Pair<String, Int64>("s", 2)
                    )
                p
            }
        """
        @Assert(parse(test).isSome())
    }
}
