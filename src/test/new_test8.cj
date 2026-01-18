package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserMegaProgramTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func megaProgram_parse_test() {
        let test = """
            interface Printable {
                func print(): Unit
            }

            interface Seq<T> {
                func next(): ?T
                func reset(): Unit
            }

            open class Base {
                let id: Int64 = 0
                open func name(): String { "Base" }
            }

            abstract class AbstractBox<T> <: Base & Printable {
                let v: T
                init(v: T) {
                    this.v = v
                }
                func print(): Unit { println(this.name()) }
                func name(): String { "AbstractBox" }
                func get(): T
            }

            class IntBox <: AbstractBox<Int64> {
                init(v: Int64) { super(v) }
                func get(): Int64 { v }
                func name(): String { "IntBox" }
            }

            class PairBox<A, B> {
                let a: A
                let b: B
                init(a: A, b: B) {
                    this.a = a
                    this.b = b
                }
                func left(): A { a }
                func right(): B { b }
            }

            class Counter <: Seq<Int64> {
                var n: Int64 = 0
                func next(): ?Int64 {
                    if (n < 3) {
                        let v = n
                        n = n + 1
                        Option<Int64>.Some(v)
                    } else {
                        Option<Int64>.None
                    }
                }
                func reset(): Unit { n = 0 }
            }

            func add(a: Int64, b: Int64): Int64 { a + b }
            func twice(f: (Int64)->Int64, x: Int64): Int64 { f(f(x)) }

            func buildPair<T>(x: T): PairBox<T, T> {
                PairBox<T, T>(x, x)
            }

            func choose(flag: Bool, a: Int64, b: Int64): Int64 {
                if (flag) { a } else { b }
            }

            func useSeq(s: Seq<Int64>): Int64 {
                let v = s.next()
                if (v.isNone()) {
                    return 0
                }
                v.getOrThrow()
            }

            main() {
                let b: IntBox = IntBox(7)
                let p: PairBox<Int64, Int64> = buildPair<Int64>(3)
                let x: Int64 = twice(add, 2)
                let y: Int64 = choose(true, p.left(), p.right())
                let t: (Int64, Bool, String) = (x, true, "ok")

                b.print()
                println(b.get())
                println(y)

                let c: Counter = Counter()
                let r: Int64 = useSeq(c)
                println(r)

                if (b is Base) { println(1) } else { println(0) }
                let maybe = b as Base
                if (maybe.isSome()) { println(2) } else { println(3) }

                while (true) {
                    let v = c.next()
                    if (v.isNone()) { return 0 }
                    println(v.getOrThrow())
                }
            }
        """

        @Assert(parse(test).isSome())
    }
}
