package cjcj.executor.values

import cjcj.executor.utils.*
import cjcj.executor.types.*
import cjcj.visitor.*
import cjcj.scanner.TokenKind
import cjcj.scanner.Token
import std.convert.*
import std.collection.ArrayList
import std.collection.collectArray
import std.reflect.ClassTypeInfo

open class Effect <: Exception {
    Effect(public let from: Node) {}

    public func toString(): String {
        "Unhandled Effect ${ClassTypeInfo.of(this).name} from token: ${getPosition(from)}"
    }
}

class BreakEffect <: Effect {
    BreakEffect(from: Node) {
        super(from)
    }
}

class ContinueEffect <: Effect {
    ContinueEffect(from: Node) {
        super(from)
    }
}

class ReturnEffect <: Effect {
    ReturnEffect(from: Node, public let value: Value) {
        super(from)
    }
}

public open class Evaluator <: Visitor<Value> {
    public Evaluator(var context: Context) {}

    public func evalBody(block: Block): Value {
        var returnVal: Value
        try {
            returnVal = block.traverse(this)
        } catch (e: ReturnEffect) {
            returnVal = e.value
        }
        returnVal
    }

    public open override func visit(_: Program): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Program")
    }
    public open override func visit(expr: BinaryExpr): Value {
        let left = expr.left.traverse(this)
        if (expr.oper.kind == TokenKind.AND || expr.oper.kind == TokenKind.OR) {
            let isOr = (expr.oper.kind == TokenKind.OR)
            let lvalue = left.castBooleanOrThrow()
            if ((lvalue && isOr) || (!lvalue && !isOr)) {
                // when and: isOr = false, return false
                // when or: isOr = true, return true
                return Value.from(isOr)
            }
            let right = expr.right.traverse(this)
            return Value.from(right.castBooleanOrThrow())
        }
        let right = expr.right.traverse(this)
        try {
            match (expr.oper.kind) {
                case TokenKind.ADD => opAdd(left, right)
                case TokenKind.SUB => opSub(left, right)
                case TokenKind.MUL => opMul(left, right)
                case TokenKind.DIV => opDiv(left, right)
                case TokenKind.MOD => opMod(left, right)
                case TokenKind.EQUAL => opEqual(left, right)
                case TokenKind.NOTEQ => opNotEq(left, right)
                case TokenKind.LT => opLt(left, right)
                case TokenKind.LE => opLe(left, right)
                case TokenKind.GT => opGt(left, right)
                case TokenKind.GE => opGe(left, right)
                case TokenKind.EXP => opExp(left, right)
                case _ => unreachable()
            }
        } catch (e: OverflowException) {
            match (e.message) {
                case "add" => throw CjcjRuntimeErrorWithLocation(ErrorCode.ADD_OVERFLOW,
                    "overflow add: left = ${left}, right = ${right}", expr)
                case "sub" => throw CjcjRuntimeErrorWithLocation(ErrorCode.SUB_OVERFLOW,
                    "overflow sub: left = ${left}, right = ${right}", expr)
                case "mul" => throw CjcjRuntimeErrorWithLocation(ErrorCode.MUL_OVERFLOW,
                    "overflow mul: left = ${left}, right = ${right}", expr)
                case "pow" => throw CjcjRuntimeErrorWithLocation(ErrorCode.EXP_OVERFLOW,
                    "overflow exp: left = ${left}, right = ${right}", expr)
                case _ => throw Exception("unknown overflow operation `${e.message}`")
            }
        } catch (e: CjcjRuntimeError) {
            throw CjcjRuntimeErrorWithLocation(e.code, e.extraMessage, expr)
        }
    }

    public open override func visit(expr: UnaryExpr): Value {
        let right = expr.right.traverse(this)
        withLocation(expr) {
            match (expr.oper.kind) {
                case TokenKind.NOT => opNot(right)
                case TokenKind.SUB => opNeg(right)
                case _ => unreachable()
            }
        }
    }

    public open override func visit(par: ParenExpr): Value {
        par.parenthesizedExpr.traverse(this)
    }

    public open override func visit(lit: LitConstExpr): Value {
        match (lit.literal.kind) {
            case TokenKind.INTEGER_LITERAL => Value.from(Int64.parse(lit.literal.value))
            case TokenKind.STRING_LITERAL => Value.from(lit.literal.value)
            case TokenKind.BOOL_LITERAL => Value.from(Bool.parse(lit.literal.value))
            case TokenKind.UNIT_LITERAL => Value.from(())
            case _ => unreachable()
        }
    }

    public open override func visit(_: TupleExpr): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Tuple Expression")
    }

    public open override func visit(expr: AssignExpr): Value {
        let right = expr.right.traverse(this)
        let lvalue = expr.left.traverse(LValueEvaluator(this))
        withLocation(expr.left) {lvalue.context.set(lvalue.name, right)}
        Value.VUnit
    }

    public open override func visit(ref: RefExpr): Value {
        withLocation(ref) {context.get(ref.identifier.value)}
    }

    public open override func visit(block: Block): Value {
        var ret = Value.VUnit
        for (stmt in block.nodes.iterator()) {
            ret = stmt.traverse(this)
        }
        return ret
    }

    public open override func visit(expr: IfExpr): Value {
        if (expr.condition.traverse(this).castBooleanOrThrow()) {
            expr.ifBlock.traverse(Evaluator(Context(context, TypeContext.getContext(expr.ifBlock))))
        } else if (expr.elseBranch is Block) {
            expr.elseBranch.traverse(Evaluator(Context(context, TypeContext.getContext(expr.elseBranch))))
        } else {
            expr.elseBranch.traverse(this)
        }
    }

    public open override func visit(expr: WhileExpr): Value {
        while (expr.condition.traverse(this).castBooleanOrThrow()) {
            try {
                expr.block.traverse(Evaluator(Context(context, TypeContext.getContext(expr.block))))
            } catch (_: ContinueEffect) {
                continue
            } catch (_: BreakEffect) {
                break
            }
        }
        Value.from(())
    }

    public open override func visit(call: CallExpr): Value {
        match (TypeManager.getType(call.callee)) {
            case ty: TType =>
                // init object
                let ctxt = Context(Context.globalContext, ty.ty.members)
                if (!(ty.ty is TClass)) {
                    unreachable()
                }
                let obj = Value.VObject(ty.ty, ctxt)
                ctxt.syncFuncsForObject()
                TypeManager.classTypeToDecl(ty.ty).body.traverse(Evaluator(ctxt))
                if (let Some(fn) <- ctxt.tryGet("init")) {
                    withLocation(call) {
                        apply(fn, call.arguments.iterator().map {it => it.traverse(this)})
                    }
                }
                ctxt.checkInitialized()
                obj
            case _ =>
                let callee = call.callee.traverse(this)
                withLocation(call) {
                    apply(callee, call.arguments.iterator().map {it => it.traverse(this)})
                }
        }
    }

    public static func apply(callee: Value, args: Iterable<Value>): Value {
        match (callee) {
            case Value.VFunc(FuncValue.Normal(fnWithCtxt), self) =>
                let fn = fnWithCtxt.declWithTyCtx.decl
                let ctxt = Context(fnWithCtxt)

                if (let Some(s) <- self) {
                    ctxt.declareThis(s)
                }

                for ((param, arg) in fn.params.iterator().zip(args.iterator())) {
                    ctxt.declare(
                        id: param.name.value,
                        value: arg
                    )
                }

                let eval = Evaluator(ctxt)
                eval.evalBody(fn.block.getOrThrow())
            case Value.VFunc(FuncValue.BuiltIn(_, fn), self) => fn(self, args.iterator() |> collectArray)
            case _ => unreachable()
        }
    }

    public open override func visit(ret: ReturnExpr): Value {
        throw ReturnEffect(ret, match (ret.expr) {
            case Some(expr) => expr.traverse(this)
            case None => Value.VUnit
        })
    }

    public open override func visit(jmp: JumpExpr): Value {
        match (jmp.keyword.kind) {
            case TokenKind.BREAK => throw BreakEffect(jmp)
            case TokenKind.CONTINUE => throw ContinueEffect(jmp)
            case _ => unreachable()
        }
    }

    public open override func visit(decl: VarDecl): Value {
        let id = decl.identifier.value
        let value: ?Value = match (decl.initializer) {
            case Some(v) => v.traverse(this)
            case None => None
        }
        match (decl.keyword.kind) {
            case TokenKind.LET => context.declare(id: id, value: value)
            case TokenKind.VAR => context.declare(id: id, value: value)
            case _ => unreachable()
        }
        Value.from(())
    }

    public open override func visit(_: FuncParam): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Function Paramters")
    }

    public open override func visit(decl: FuncDecl): Value {
        context.declareFunc(decl.identifier.value)
        Value.VUnit
    }

    public open override func visit(_: MainDecl): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Main Declaration")
    }

    public open override func visit(_: ClassDecl): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Class Declaration")
    }

    public open override func visit(body: Body): Value {
        for (decl in body.decls) {
            if (let varDecl: VarDecl <- decl) {
                varDecl.traverse(this)
            }
        }
        Value.VUnit
    }

    public open override func visit(arg: Argument): Value {
        arg.expr.traverse(this)
    }

    public open override func visit(_: TypeNode): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Type Node")
    }

    public open override func visit(_: PrimitiveType): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Primitive Types")
    }

    public open override func visit(_: RefType): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Reference Type")
    }

    public open override func visit(_: VariableReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Variable Reference (ASG)")
    }

    public open override func visit(_: FuncReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Function Reference (ASG)")
    }

    public open override func visit(_: ClassReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Class Reference (ASG)")
    }

    public open override func visit(_: VarDeclWithRef): Value {
        throw UnsupportedException(
            "Unimplemented method for Visitor : Variable Declaration with" + "References Stored (ASG)")
    }

    public open override func visit(_: FuncDeclWithRef): Value {
        throw UnsupportedException(
            "Unimplemented method for Visitor : Function Declaration with" + "References Stored (ASG)")
    }

    public open override func visit(_: MainDeclWithRef): Value {
        throw UnsupportedException(
            "Unimplemented method for Visitor : Main Declaration with" + "References Stored (ASG)")
    }

    public open override func visit(_: ClassDeclWithRef): Value {
        throw UnsupportedException(
            "Unimplemented method for Visitor : Class Declaration with" + "References Stored (ASG)")
    }

    public open override func visit(expr: MemberAccess): Value {
        match (TypeManager.getType(expr.baseExpr)) {
            case ty: TType =>
                // Currently there are no static members except built-ins
                ty.members.getBuiltIn(expr.field.value).toValue(None)
            case baseType =>
                let base = expr.baseExpr.traverse(this)
                match (base) {
                    case Value.VOption(_) => baseType.members.getBuiltIn(expr.field.value).toValue(base)
                    case Value.VObject(_, ctxt) => withLocation(expr) {ctxt.get(expr.field.value)}
                    case _ => unreachable()
                }
        }
    }

    public open override func visit(_: IndexAccess): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Index Access")
    }

    public open override func visit(_: PrimitiveTypeExpr): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Primitive type expression")
    }

    public open override func visit(_: RefExprWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Reference expression with reference")
    }

    public open override func visit(_: ThisSuperExpr): Value {
        context.getThis()
    }

    public open override func visit(_: ThisSuperReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : This Super reference")
    }

    public open override func visit(_: CallExprWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Call expression with reference")
    }

    public open override func visit(_: MemberAccessWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Member access with reference")
    }

    public open override func visit(_: InterfaceDecl): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Declaration")
    }

    public open override func visit(_: InterfaceDeclWithRef): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Declaration with reference")
    }

    public open override func visit(_: InterfaceReference): Value {
        throw UnsupportedException("Unimplemented method for Visitor : Interface Reference")
    }
}
