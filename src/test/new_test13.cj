package cjcj.test

import cjcj.visitor.*
import cjcj.parser
import cjcj.scanner.*
import cjcj.executor.types.{TypeContext, TypeManager}
import cjcj.executor.values.{collectTopLevelContext, Evaluator, Context, Value, HeapManager}
import std.env.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class RuntimeOopLargeProgramTests {
    private func resetGlobalState(): Unit {
        TypeManager.resetForTests()
        TypeContext.resetForTests()
        Context.resetForTests()
        HeapManager.INSTANCE.resetForTests()
    }

    private func parseProgram(src: String): Program {
        let tokens = Scanner(src.toRuneArray()).scanTokens().toArray()
        let program = parser.Parser(tokens, parser.Reporter(getStdErr(), tokens)).parse()
        program.getOrThrow()
    }

    private func runMain(src: String): Value {
        resetGlobalState()
        let program = parseProgram(src)
        let (context, mainDecl) = collectTopLevelContext(program)
        let evaluator = Evaluator(Context(context, TypeContext.getContext(mainDecl)))
        evaluator.evalBody(mainDecl.block)
    }

    @TestCase
    func oopLargeProgram_test() {
        let src = """
            open class Shape {
                let id: Int64 = 0
                open func area(): Int64 { 0 }
                open func name(): String { "Shape" }
                func tagged(): String { name() }
            }

            class Rect <: Shape {
                let w: Int64
                let h: Int64
                init(w: Int64, h: Int64) {
                    this.w = w
                    this.h = h
                }
                override func area(): Int64 { w * h }
                override func name(): String { "Rect" }
            }

            class Square <: Shape {
                let s: Int64
                init(s: Int64) { this.s = s }
                override func area(): Int64 { s * s }
                override func name(): String { "Square" }
            }

            class Holder {
                let s: Shape
                init(s: Shape) { this.s = s }
                func maybeSquare(): ?Square {
                    if (s is Square) { s as Square } else { Option<Square>.None }
                }
            }

            main(){
                let a: Shape = Rect(3, 4)
                let b: Shape = Square(5)
                let h: Holder = Holder(b)
                gc()
                let m: ?Square = h.maybeSquare()
                var sum: Int64 = a.area() + b.area()
                if (m.isSome()) {
                    sum = sum + m.getOrThrow().area()
                }
                gc()
                sum
            }
        """
        @Assert(runMain(src).toValueString() == "62")
    }
}
