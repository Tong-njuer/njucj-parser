package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ParserComplexClassAndInterfaceTests {
    private func parse(test: String): ?Program {
        let tokens = Scanner(test.toRuneArray()).scanTokens().toArray()
        parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
    }

    @TestCase
    func interfaceMultipleSupertypes_test() {
        let test = """
            interface I0 { func f(): Unit }
            interface I1 { func g(): Unit }
            interface I2 <: I0 & I1 { func h(): Unit }
            main(){ 1 }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func classWithInitAndMembers_test() {
        let test = """
            class A {
                let x: Int64 = 1
                var y: Int64
                init(a: Int64) {
                    y = a
                }
                func sum(): Int64 {
                    x + y
                }
            }
            main(){ A(1) }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func classWithGenericParams_test() {
        let test = """
            class Box<T> {
                let v: T
                init(v: T) { this.v = v }
                func get(): T { v }
            }
            main(){ Box<Int64>(1) }
        """
        @Assert(parse(test).isSome())
    }

    @TestCase
    func functionWithWildcardParam_test() {
        let test = """
            func f(_: Int64, x: Bool): Unit { }
            main(){ f(1, true) }
        """
        @Assert(parse(test).isSome())
    }
}
