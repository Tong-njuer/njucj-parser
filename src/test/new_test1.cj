package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserOopSyntaxTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func interfaceInherit_test() {
        let test = """
            interface I0 { func f(): Int64 }
            interface I1 <: I0 { func g(): Unit }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func classInheritAndInterface_test() {
        let test = """
            open class A { }
            interface I { func f(): Int64 }
            class B <: A & I { func f(): Int64 { 1 } }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func abstractClassMembers_test() {
        let test = """
            abstract class A {
                var x: Int64
                func f(): Int64
                func g(): Unit { }
            }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func functionModifiersInClass_test() {
        let test = """
            open class A {
                open func f(): Unit { }
                override func g(): Unit { }
            }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func superInitCall_test() {
        let test = """
            open class A { init(a: Int64){ } }
            class B <: A {
                init() {
                    super(1)
                }
            }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func superMemberAccess_test() {
        let test = """
            open class A { let x: Int64 = 1; func f(): Int64 { 1 } }
            class B <: A {
                func g(): Int64 { super.f() }
            }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func thisInClass_test() {
        let test = """
            class A { func f(): A { this } }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func typeAnyNothing_test() {
        let test = """
            main(){
                let a: Any
                let b: Nothing
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func optionType_test() {
        let test = """
            main(){
                let x: Option<Int64>
                let y: ?String
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func funcTypeNested_test() {
        let test = """
            main(){
                let f: (Int64, (Int64)->Int64) -> (Int64)->Int64
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func tupleTypeAndExpr_test() {
        let test = """
            main(){
                let t: (Int64, Bool, String)
                (1, true, "s")
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func isAsExprComplex_test() {
        let test = """
            main(){
                let a: Any = 1
                (a as Int64)
                (a is Int64)
            }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func memberAccessChain_test() {
        let test = """
            class A { func f(): A { A() } }
            main(){
                A().f().f()
            }
        """
        @Assert(parse(test).isSome())
    }
}