package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserTopLevelAndSeparatorTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func topLevelAfterMain_test() {
        let test = """
            class A { }
            main(){ 1 }
            func g(): Unit { }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func interfaceDefaultImpl_test() {
        let test = """
            interface I {
                func f(): Int64 { 1 }
                func g(): Unit
            }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func semicolonSeparatedTopLevel_test() {
        let test = """
            class A { }; interface I { func f(): Unit }; main(){ 1 };
            func g(): Unit { };
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func blockWithSemicolons_test() {
        let test = """
            main(){
                let a: Int64 = 1; let b: Int64 = 2; a + b;
            }
        """
        @Assert(parse(test).isSome())
    }
}