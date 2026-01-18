package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserGenericAndTypeArgsTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func genericFuncCall_test() {
        let test = """
            func id<T>(x: T): T { x }
            main(){
                id<Int64>(1)
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func memberAccessWithTypeArgs_test() {
        let test = """
            class Box<T> { func get(): T { this } }
            main(){
                Box<Int64>.get<Int64>(1)
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func nestedTypeArgs_test() {
        let test = """
            main(){
                let a: Option<Option<Int64>>
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func typeArgsOnRefExpr_test() {
        let test = """
            func f<T>(x: T): T { x }
            main(){
                let g = f<Int64>
                g(1)
            }
        """
        @Assert(parse(test).isSome())
    }
}