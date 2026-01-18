package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserExpressionStressTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func complexExpressionChain_test() {
        let test = """
            main(){
                let a: Int64 = (1 + 2) * 3 ** 2 - -4
                a
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func nestedIfElseChain_test() {
        let test = """
            main(){
                if (true) { 1 }
                else if (false) { 2 }
                else { 3 }
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func multilineCallSuffix_test() {
        let test = """
            func f(a: Int64, b: Int64, c: Int64): Int64 { a + b + c }
            main(){
                f(
                    1,
                    2,
                    3
                )
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func tupleIndexMemberChain_test() {
        let test = """
            class A { func f(): A { A() } }
            main(){
                A().f()[0].f()
            }
        """
        @Assert(parse(test).isSome())
    }
}
