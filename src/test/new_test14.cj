package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserBonusGenericStressTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func genericStressProgram_parse_test() {
        let test = """
            class Map<K, V> {
                let k: K
                let v: V
                init(k: K, v: V) { this.k = k; this.v = v }
                func swap(): Map<V, K> { Map<V, K>(v, k) }
            }

            class Box<T> {
                let value: T
                init(v: T) { value = v }
                func map<R>(f: (T) -> R): Box<R> { Box<R>(f(value)) }
            }

            func inc(x: Int64): Int64 { x + 1 }
            func toStr(y: Int64): String { y.toString() }
            func pick(v: Map<Int64, String>): String { "x" }

            func compose<A, B, C>(f: (A) -> B, g: (B) -> C): (A) -> C {
                func h(x: A): C { g(f(x)) }
                h
            }

            main(){
                let m: Map<Map<Int64, String>, Map<Bool, Int64>> =
                    Map<Map<Int64, String>, Map<Bool, Int64>>(
                        Map<Int64, String>(1, "a"),
                        Map<Bool, Int64>(true, 2)
                    )
                let b: Box<Map<Int64, String>> = Box<Map<Int64, String>>(m.swap())
                let f: (Int64) -> String = compose<Int64, Int64, String>(inc, toStr)
                b.map<String>(pick)
            }
        """
        @Assert(parse(test).isSome())
    }
}
