package cjcj.executor.types

import cjcj.executor.utils.*
import cjcj.visitor.*
import cjcj.scanner.TokenKind
import std.collection.{ArrayList}
import std.reflect.ClassTypeInfo

private let EMPTY_INIT_TYPE = TypeManager.getTFunction([], TypeManager.TUnit)

public abstract class TypeChecker <: Visitor<CJType> {
    public TypeChecker(protected var context: TypeContext, protected let inLoop: Bool) {}

    public open func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): TypeChecker

    public open override func visit(decl: VarDecl): CJType {
        let id = decl.identifier.value
        let declType: ?CJType = match (decl.declType) {
            case Some(t) => TypeManager.typeNodeToType(t)
            case None => throw Exception("Variable `${id}` at line ${decl.identifier.pos.line} missing type declaration.")
        }
        let initializerType: ?CJType = match (decl.initializer) {
            case Some(v) => Some(v.traverse(this))
            case None => None
        }
        let ty = match ((declType, initializerType)) {
            case (Some(td), Some(ti)) =>
                if (!TypeManager.isSubtype(td, ti)) {
                    throw CjcjRuntimeErrorWithLocation(ErrorCode.DEF_TYPE_MISMATCH,
                        "Cannot assign value of type `${ti}` to variable `${id}` of type `${td}`.", decl)
                } else {
                    td
                }
            case (Some(td), None) => td
            case (None, _) => unreachable()
        }
        withLocation(decl) {
            => match (decl.keyword.kind) {
                case TokenKind.LET => context.declare(id: id, ty: ty, hasInitializer: initializerType.isSome(),
                    kind: DefKind.Let)
                case TokenKind.VAR => context.declare(id: id, ty: ty, hasInitializer: initializerType.isSome(),
                    kind: DefKind.Var)
                case _ => throw Exception("Unknown Variable Declaration Type `${decl.keyword.kind}`")
            }
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: FuncDecl): CJType {
        if (decl.block.isNone()) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                "Function `${decl.identifier.value}` has no body.", decl)
        }
        let fnWithTyCtx = withLocation(decl) {
            => context.declare(funcDecl: decl)
        }
        FuncTypeChecker(
            TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
            funcDecl: decl,
            retTy: Some(fnWithTyCtx.ty.returnType),
            self: None
        ).evalBody(decl.block.getOrThrow(), decl.params)
        TypeManager.TUnit
    }

    public open override func visit(expr: BinaryExpr): CJType {
        TypeManager.recordType(expr) {
            let left = expr.left.traverse(this)
            if (expr.oper.kind == TokenKind.AND || expr.oper.kind == TokenKind.OR) {
                let isOr = (expr.oper.kind == TokenKind.OR)
                if (!TypeManager.isSubtype(TypeManager.TBool, left)) {
                    throw CjcjRuntimeErrorWithLocation(if (isOr) {
                        ErrorCode.OR_TYPE_MISMATCH
                    } else {
                        ErrorCode.AND_TYPE_MISMATCH
                    }, "operator's left operand is not a Boolean: ${left}", expr)
                }
                let right = expr.right.traverse(this)
                if (!TypeManager.isSubtype(TypeManager.TBool, right)) {
                    throw CjcjRuntimeErrorWithLocation(if (isOr) {
                        ErrorCode.OR_TYPE_MISMATCH
                    } else {
                        ErrorCode.AND_TYPE_MISMATCH
                    }, "operator's right operand is not a Boolean: ${right}", expr.right)
                }
                return TypeManager.TBool
            }
            let right = expr.right.traverse(this)
            return withLocation(expr) {
                match (expr.oper.kind) {
                    case TokenKind.ADD | TokenKind.SUB | TokenKind.MUL | TokenKind.DIV | TokenKind.MOD | TokenKind.EXP => opTypeArithmetic(
                        left, right, expr.oper.kind)
                    case TokenKind.EQUAL | TokenKind.NOTEQ | TokenKind.LT | TokenKind.LE | TokenKind.GT | TokenKind.GE => opTypeCompare(
                        left, right, expr.oper.kind)
                    case _ => throw UnsupportedException("Unimplemented Binary Operator `${expr.oper.kind}`")
                }
            }
        }
    }

    public open override func visit(expr: UnaryExpr): CJType {
        TypeManager.recordType(expr) {
            let right = expr.right.traverse(this)
            withLocation(expr) {
                opTypeUnary(right, expr.oper.kind)
            }
        }
    }

    public open override func visit(par: ParenExpr): CJType {
        TypeManager.recordType(par, par.parenthesizedExpr.traverse(this))
    }

    public open override func visit(lit: LitConstExpr): CJType {
        TypeManager.recordType(lit) {
            match (lit.literal.kind) {
                case TokenKind.INTEGER_LITERAL => TypeManager.TInt64
                case TokenKind.STRING_LITERAL => TypeManager.TString
                case TokenKind.BOOL_LITERAL => TypeManager.TBool
                case TokenKind.UNIT_LITERAL => TypeManager.TUnit
                case _ => throw UnsupportedException("Unimplemented Literal Type `${lit.literal}`")
            }
        }
    }

    public open override func visit(expr: AssignExpr): CJType {
        let right = expr.right.traverse(this)
        let lvalue = expr.left.traverse(LValueTypeChecker(this))
        withLocation(expr.left) {lvalue.context.set(lvalue.name, right)}
        TypeManager.TUnit
    }

    public open override func visit(ref: RefExpr): CJType {
        TypeManager.recordType(ref) {
            if (ref.identifier.value == "Option") {
                let optionType = TypeManager.getTOption(TypeManager.typeNodeToType(ref.typeArguments[0]))
                return TypeManager.getTType(optionType)
            }
            withLocation(ref) {context.get(ref.identifier.value)}
        }
    }

    public open override func visit(block: Block): CJType {
        if (block.nodes.size == 0) {
            return TypeManager.recordType(block, TypeManager.TUnit)
        }
        for (stmt in block.nodes[..block.nodes.size - 1]) {
            match (stmt) {
                case ifExpr: IfExpr => handleIf(ifExpr, isValueUsed: false)
                case _ => stmt.traverse(this)
            }
        }
        let ret = block.nodes[block.nodes.size - 1].traverse(this)
        TypeManager.recordType(block, ret)
    }

    public open override func visit(call: CallExpr): CJType {
        TypeManager.recordType(call) {
            let callee = call.callee.traverse(this)
            match (callee) {
                case fnTy: TFunction =>
                    if (fnTy.paramTypes.size != call.arguments.size) {
                        throw CjcjRuntimeErrorWithLocation(
                            ErrorCode.CALL_ARG_COUNT_MISMATCH,
                            "Function of type `${fnTy}` expects ${fnTy.paramTypes.size} arguments, " +
                                "but got ${call.arguments.size}.",
                            call
                        )
                    }
                    for ((index, (paramTy, argTy)) in fnTy
                            .paramTypes
                            .iterator()
                            .zip(call.arguments.iterator().map {arg => arg.traverse(this)})
                            .enumerate()) {
                        if (!TypeManager.isSubtype(paramTy, argTy)) {
                            throw CjcjRuntimeErrorWithLocation(
                                ErrorCode.CALL_ARG_TYPE_MISMATCH,
                                "Function of type `${fnTy}` expects argument ${index} to be of type `${paramTy}`, " +
                                    "but got `${argTy}`.",
                                call.arguments[index]
                            )
                        }
                    }
                    fnTy.returnType
                case ty: TType =>
                    let fnTy = if (let Some(rec) <- ty.ty.members.getRecord("init")) {
                        (rec.ty as TFunction).getOrThrow()
                    } else {
                        EMPTY_INIT_TYPE
                    }
                    if (fnTy.paramTypes.size != call.arguments.size) {
                        throw CjcjRuntimeErrorWithLocation(
                            ErrorCode.CALL_ARG_COUNT_MISMATCH,
                            "Constructor of type `${fnTy}` for `${ty.ty}` expects ${fnTy.paramTypes.size} arguments, " +
                                "but got ${call.arguments.size}.",
                            call
                        )
                    }
                    for ((index, (paramTy, argTy)) in fnTy
                            .paramTypes
                            .iterator()
                            .zip(call.arguments.iterator().map {arg => arg.traverse(this)})
                            .enumerate()) {
                        if (!TypeManager.isSubtype(paramTy, argTy)) {
                            throw CjcjRuntimeErrorWithLocation(
                                ErrorCode.CALL_ARG_TYPE_MISMATCH,
                                "Constructor of type `${fnTy}` for `${ty.ty}` expects argument ${index} to be of type `${paramTy}`, " +
                                    "but got `${argTy}`.",
                                call
                            )
                        }
                    }
                    ty.ty
                case _ => throw CjcjRuntimeErrorWithLocation(
                    ErrorCode.CALLEE_NOT_FUNCTION,
                    "Callee `${call.callee.prettyPrint()}` is not a function, but ${ClassTypeInfo.of(callee)}.",
                    call
                )
            }
        }
    }

    public func handleIf(expr: IfExpr, isValueUsed!: Bool) {
        if (!TypeManager.isSubtype(TypeManager.TBool, expr.condition.traverse(this))) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.IF_TYPE_MISMATCH, "if condition is not a Boolean",
                expr.condition)
        }
        let ifBlockType = expr
            .ifBlock
            .traverse(
                buildNestedScopeTypeChecker(
                    TypeContext.buildContext(expr.ifBlock, context, ContextLevel.makeExpr(context.level)), inLoop))
        let elseBranchType = if (expr.elseBranch is Block) {
            expr
                .elseBranch
                .traverse(
                    buildNestedScopeTypeChecker(
                        TypeContext.buildContext(expr.elseBranch, context, ContextLevel.makeExpr(context.level)), inLoop))
        } else {
            // expr.elseBranch is IfExpr
            // i.e. "else if"
            expr.elseBranch.traverse(this);
        }
        let ty = TypeManager.coerceTypes(ifBlockType, elseBranchType)
        if (ty == TypeManager.INVALID && isValueUsed) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.IF_TYPE_MISMATCH,
                "if expression branches have incompatible types: `${ifBlockType}` and `${elseBranchType}`", expr)
        }
        TypeManager.recordType(expr, ty)
    }

    public open override func visit(expr: IfExpr): CJType {
        handleIf(expr, isValueUsed: true)
    }

    public open override func visit(expr: WhileExpr): CJType {
        if (!TypeManager.isSubtype(TypeManager.TBool, expr.condition.traverse(this))) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.WHILE_TYPE_MISMATCH, "while condition is not a Boolean",
                expr.condition)
        }
        expr
            .block
            .traverse(
                buildNestedScopeTypeChecker(
                    TypeContext.buildContext(expr.block, context, ContextLevel.makeExpr(context.level)), true))
        TypeManager.TUnit
    }

    public open override func visit(jmp: JumpExpr): CJType {
        if (!inLoop) {
            match (jmp.keyword.kind) {
                case TokenKind.BREAK => throw CjcjRuntimeErrorWithLocation(ErrorCode.BREAK_OUTSIDE_LOOP, "", jmp)
                case TokenKind.CONTINUE => throw CjcjRuntimeErrorWithLocation(ErrorCode.CONTINUE_OUTSIDE_LOOP, "", jmp)
                case _ => throw Exception("unknown jump keyword: ${jmp.keyword}")
            }
        }
        TypeManager.TNothing
    }

    public open override func visit(arg: Argument): CJType {
        TypeManager.recordType(arg, arg.expr.traverse(this))
    }

    public open override func visit(expr: MemberAccess): CJType {
        withLocation(expr) {
            TypeManager.recordType(expr, expr.baseExpr.traverse(this).members.get(expr.field.value))
        }
    }
}

public open class FuncTypeChecker <: TypeChecker {
    public FuncTypeChecker(context: TypeContext, inLoop!: Bool = false, private let funcDecl!: Decl,
        private let retTy!: ?CJType, private let self!: ?CJType) {
        super(context, inLoop)
    }

    public open override func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): FuncTypeChecker {
        FuncTypeChecker(context, inLoop: inLoop, funcDecl: funcDecl, retTy: retTy, self: self)
    }

    private func validateReturn(returnType: CJType): Unit {
        if (let Some(ty) <- retTy && !TypeManager.isSubtype(ty, returnType)) {
            throw CjcjRuntimeErrorWithLocation(
                ErrorCode.FUNC_RETURN_TYPE_MISMATCH,
                "Function `${funcDecl.identifier.value}` expects return type `${ty}`, " + "but got `${returnType}`.",
                funcDecl
            )
        }
    }

    public func evalBody(block: Block, params: ArrayList<FuncParam>): Unit {
        for (param in params) {
            withLocation(param) {
                context.declare(
                    id: param.name.value,
                    ty: TypeManager.typeNodeToType(param.paramType),
                    hasInitializer: true,
                    kind: DefKind.Param
                )
            }
        }
        let returnType = block.traverse(this)
        validateReturn(returnType)
    }

    public func evalBody(block: Block, param: ?FuncParam): Unit {
        if (let Some(p) <- param) {
            context.declare(
                id: p.name.value,
                ty: TypeManager.typeNodeToType(p.paramType),
                hasInitializer: true,
                kind: DefKind.Param
            )
        }
        let returnType = block.traverse(this)
        validateReturn(returnType)
    }

    public open override func visit(ret: ReturnExpr): CJType {
        validateReturn((ret.expr?.traverse(this)).getOrDefault {TypeManager.TUnit})
        TypeManager.TNothing
    }

    public open override func visit(expr: ThisSuperExpr): CJType {
        TypeManager.recordType(expr) {
            // TODO: deal with super
            self.getOrThrow {
                CjcjRuntimeErrorWithLocation(
                    ErrorCode.THIS_SUPER_OUTSIDE_CLASS,
                    "`this` is not defined in the current context.",
                    expr
                )
            }
        }
    }

    public open override func visit(decl: FuncDecl): CJType {
        if (decl.block.isNone()) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                "Function `${decl.identifier.value}` has no body.", decl)
        }
        let fnWithTyCtx = withLocation(decl) {
            => context.declare(funcDecl: decl)
        }
        FuncTypeChecker(
            TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
            funcDecl: decl,
            retTy: Some(fnWithTyCtx.ty.returnType),
            self: self
        ).evalBody(decl.block.getOrThrow(), decl.params)
        TypeManager.TUnit
    }
}

public open class Stage1Checker <: Visitor<Unit> {
    public Stage1Checker(private var context: TypeContext) {}

    public open override func visit(program: Program): Unit {
        for (decl in program.decls) {
            decl.traverse(this)
        }
    }

    public open override func visit(_: VarDecl): Unit {}

    public open override func visit(_: FuncDecl): Unit {}

    public open override func visit(decl: ClassDecl): Unit {
        let cls = TypeManager.getTClass(decl)
        context.declare(ty: cls)
    }

    public open override func visit(_: MainDecl): Unit {}
}

public open class Stage2Checker <: Visitor<Unit> {
    public Stage2Checker(private var context: TypeContext) {}

    public open override func visit(program: Program): Unit {
        for (decl in program.decls) {
            decl.traverse(this)
        }
    }

    public open override func visit(decl: VarDecl): Unit {
        let declType = TypeManager.typeNodeToType(decl.declType.getOrThrow {
            Exception("Variable `${decl.identifier.value}` missing type declaration.")
        })
        withLocation(decl) {
            match (decl.keyword.kind) {
                case TokenKind.LET => context.declare(id: decl.identifier.value, ty: declType,
                    hasInitializer: decl.initializer.isSome(), kind: DefKind.Let)
                case TokenKind.VAR => context.declare(id: decl.identifier.value, ty: declType,
                    hasInitializer: decl.initializer.isSome(), kind: DefKind.Var)
                case _ => throw Exception("Unknown Variable Declaration Type `${decl.keyword.kind}`")
            }
        }
    }

    public open override func visit(decl: FuncDecl): Unit {
        if (decl.block.isNone()) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                "Function `${decl.identifier.value}` has no body.", decl)
        }
        withLocation(decl) {
            => context.declare(funcDecl: decl)
        }
    }

    public open override func visit(decl: ClassDecl): Unit {
        decl.body.traverse(Stage2CustomTypeChecker(TypeManager.getType(decl)))
    }

    public open override func visit(_: MainDecl): Unit {}
}

public open class Stage3Checker <: TypeChecker {
    public Stage3Checker(context: TypeContext, inLoop!: Bool = false) {
        super(context, inLoop)
    }

    public open override func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): Stage3Checker {
        Stage3Checker(context, inLoop: inLoop)
    }

    public open override func visit(program: Program): CJType {
        for (decl in program.decls) {
            decl.traverse(this)
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: VarDecl): CJType {
        let declType = context.get(decl.identifier.value)
        let initializerType: CJType = match (decl.initializer) {
            case Some(v) => v.traverse(this)
            case None => throw CjcjRuntimeErrorWithLocation(ErrorCode.GLOBAL_NO_INITIALIZER,
                "Global variable `${decl.identifier.value}` must have an initializer.", decl)
        }
        if (!TypeManager.isSubtype(declType, initializerType)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.DEF_TYPE_MISMATCH,
                "Cannot assign value of type `${initializerType}` to variable `${decl.identifier.value}` of type `${declType}`.",
                decl)
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: FuncDecl): CJType {
        let fnWithTyCtx = context.getFunc(decl.identifier.value)
        FuncTypeChecker(
            TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
            funcDecl: decl,
            retTy: Some(fnWithTyCtx.ty.returnType),
            self: None
        ).evalBody(decl.block.getOrThrow(), decl.params)
        TypeManager.TUnit
    }

    public open override func visit(decl: ClassDecl): CJType {
        decl.body.traverse(Stage3CustomTypeChecker(TypeManager.getType(decl)))
        TypeManager.TUnit
    }

    public open override func visit(decl: MainDecl): CJType {
        FuncTypeChecker(
            TypeContext.buildContext(decl, context, ContextLevel.Main),
            inLoop: false,
            funcDecl: decl,
            retTy: None,
            self: None
        ).evalBody(decl.block, decl.param)
        TypeManager.TUnit
    }
}

public open class Stage2CustomTypeChecker <: Visitor<Unit> {
    private let context: TypeContext

    public Stage2CustomTypeChecker(customType: CJType) {
        this.context = customType.members
    }

    public open override func visit(body: Body): Unit {
        for (member in body.decls) {
            member.traverse(this)
        }
    }

    public open override func visit(decl: VarDecl): Unit {
        let id = decl.identifier.value
        let ty: CJType = match (decl.declType) {
            case Some(t) => TypeManager.typeNodeToType(t)
            case None => throw Exception("Member variable `${id}` must have an explicit type.")
        }
        withLocation(decl) {
            match (decl.keyword.kind) {
                case TokenKind.LET => context.declare(id: id, ty: ty, hasInitializer: decl.initializer.isSome(),
                    kind: DefKind.Let)
                case TokenKind.VAR => context.declare(id: id, ty: ty, hasInitializer: decl.initializer.isSome(),
                    kind: DefKind.Var)
                case _ => throw Exception("Unknown Variable Declaration Type `${decl.keyword.kind}`")
            }
        }
    }

    public open override func visit(decl: FuncDecl): Unit {
        // TODO: Allow abstract methods
        if (decl.block.isNone()) {
            if (decl.keyword.kind == TokenKind.INIT) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY, "Instance initializer has no body.",
                    decl)
            } else {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                    "Method `${decl.identifier.value}` has no body.", decl)
            }
        }
        withLocation(decl) {
            context.declare(funcDecl: decl)
        }
    }
}

public open class Stage3CustomTypeChecker <: TypeChecker {
    private let customType: CJType

    public init(customType: CJType) {
        this(customType.members, customType)
    }

    public init(context: TypeContext, customType: CJType, inLoop!: Bool = false) {
        super(context, inLoop)
        this.customType = customType
    }

    public open override func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): Stage3CustomTypeChecker {
        Stage3CustomTypeChecker(context, customType, inLoop: inLoop)
    }

    public open override func visit(body: Body): CJType {
        for (member in body.decls) {
            member.traverse(this)
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: VarDecl): CJType {
        let id = decl.identifier.value
        if (let Some(initializer) <- decl.initializer) {
            let initializerType = initializer.traverse(this)
            let declType = context.get(id)
            if (!TypeManager.isSubtype(declType, initializerType)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.DEF_TYPE_MISMATCH,
                    "Cannot assign value of type `${initializerType}` to variable `${id}` of type `${declType}`.", decl)
            }
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: FuncDecl): CJType {
        let fnWithTyCtx = if (decl.keyword.kind == TokenKind.INIT) {
            context.getFunc("init")
        } else {
            context.getFunc(decl.identifier.value)
        }
        FuncTypeChecker(
            TypeContext.buildContext(decl, TypeContext.globalContext, ContextLevel.Method(fnWithTyCtx, customType.id)),
            funcDecl: decl,
            retTy: Some(fnWithTyCtx.ty.returnType),
            self: Some(customType)
        ).evalBody(decl.block.getOrThrow(), decl.params)
        TypeManager.TUnit
    }
}

public func typeCheck(program: Program): Unit {
    let typeContext = TypeContext.globalContext

    typeContext.declare(
        id: "println",
        ty: TypeManager.getTFunction([TypeManager.TAny], TypeManager.TUnit),
        builtIn: BuiltInValue.FnPrintln,
        kind: DefKind.Func
    )
    typeContext.declare(
        id: "String",
        ty: TypeManager.getTType(TypeManager.TString),
        hasInitializer: true,
        kind: DefKind.Type
    )
    typeContext.declare(
        id: "Option",
        ty: TypeManager.getTType(TypeManager.INVALID),
        hasInitializer: true,
        kind: DefKind.Type
    )
    typeContext.declare(
        id: "Any",
        ty: TypeManager.getTType(TypeManager.TAny),
        hasInitializer: true,
        kind: DefKind.Type
    )

    program.traverse(Stage1Checker(typeContext))
    program.traverse(Stage2Checker(typeContext))
    program.traverse(Stage3Checker(typeContext))
}
