package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserTypeAndExprEdgeTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func parenthesizedType_test() {
        let test = """
            main(){
                let x: (Int64)
                x
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func tupleLiteralMultiline_test() {
        let test = """
            main(){
                (
                    1,
                    true,
                    "s"
                )
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func nestedGenericType_test() {
        let test = """
            class Box<T> { func get(): T { this } }
            main(){
                let x: Box<Option<Int64>>
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func functionTypeParam_test() {
        let test = """
            func apply(f: (Int64, Bool) -> String, x: Int64, y: Bool): String { f(x, y) }
            main(){ apply }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func chainedCallsAndMember_test() {
        let test = """
            class A { func f(): A { A() } }
            main(){
                A().f().f()
            }
        """
        @Assert(parse(test).isSome())
    }
}