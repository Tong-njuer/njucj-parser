package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserStatementEdgeTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func emptyBlocks_test() {
        let test = """
            func f(): Unit { }
            class A { init(){ } }
            main(){ }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func nestedIfWhile_test() {
        let test = """
            main(){
                while(true){
                    if(true){ 1 } else { 2 }
                }
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func returnNoExpr_test() {
        let test = """
            func f(): Unit { return }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func callAndIndexMix_test() {
        let test = """
            main(){
                let a = 1
                a[0](1)(2)
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func chainedMemberCallIndex_test() {
        let test = """
            class A { func f(): A { A() } }
            main(){
                A().f()[0].f()
            }
        """
        @Assert(parse(test).isSome())
    }
}