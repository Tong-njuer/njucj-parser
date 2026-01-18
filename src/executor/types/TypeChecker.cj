package cjcj.executor.types

import cjcj.executor.utils.{ErrorCode, CjcjRuntimeErrorWithLocation, withLocation, unreachable}
import cjcj.visitor.*
import cjcj.scanner.TokenKind
import cjcj.scanner.Token
import cjcj.parser.NodeIdManager
import std.collection.{ArrayList, HashMap, HashSet}
import std.ast.Position
import std.reflect.ClassTypeInfo

private let EMPTY_INIT_TYPE = TypeManager.getTFunction([], TypeManager.TUnit)

private func genericNames(param: ?GenericParam): ArrayList<String> {
    let names = ArrayList<String>()
    if (let Some(p) <- param) {
        for (tok in p.parameters) {
            names.add(tok.value)
        }
    }
    names
}

private func mergeGenericNames(base: ArrayList<String>, extra: ?GenericParam): ArrayList<String> {
    if (extra.isNone()) {
        return base
    }
    let merged = ArrayList<String>()
    merged.add(all: base)
    for (tok in extra.getOrThrow().parameters) {
        merged.add(tok.value)
    }
    merged
}

public abstract class TypeChecker <: Visitor<CJType> {
    public TypeChecker(protected var context: TypeContext, protected let inLoop: Bool) {}

    public open func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): TypeChecker

    public open override func visit(decl: VarDecl): CJType {
        let id = decl.identifier.value
        let declType: ?CJType = match (decl.declType) {
            case Some(t) => TypeManager.typeNodeToType(t)
            case None => throw Exception(
                "Variable `${id}` at line ${decl.identifier.pos.line} missing type declaration.")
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
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            =>
                let fnWithTyCtx = withLocation(decl) {
                    => context.declare(funcDecl: decl)
                }
                FuncTypeChecker(
                    TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
                    funcDecl: decl,
                    retTy: Some(fnWithTyCtx.ty.returnType),
                    self: None
                ).evalBody(decl.block.getOrThrow(), decl.params)
        }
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

    public open override func visit(expr: IsExpr): CJType {
        expr.expr.traverse(this)
        TypeManager.typeNodeToType(expr.typeNode)
        TypeManager.recordType(expr, TypeManager.TBool)
    }

    public open override func visit(expr: AsExpr): CJType {
        expr.expr.traverse(this)
        let target = TypeManager.typeNodeToType(expr.typeNode)
        TypeManager.recordType(expr, TypeManager.getTOption(target))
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
            let selfTy = self.getOrThrow {
                CjcjRuntimeErrorWithLocation(
                    ErrorCode.THIS_SUPER_OUTSIDE_CLASS,
                    "`this` is not defined in the current context.",
                    expr
                )
            }
            if (expr.keyword.kind == TokenKind.SUPER) {
                let cls = (selfTy as TClass).getOrThrow {
                    CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "`super` is not defined for non-class types.",
                        expr)
                }
                match (cls.superClass) {
                    case Some(superCls) => superCls
                    case None => throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR,
                        "No superclass found for `super`.", expr)
                }
            } else {
                selfTy
            }
        }
    }

    public open override func visit(call: CallExpr): CJType {
        if (let superCall: ThisSuperExpr <- call.callee && superCall.keyword.kind == TokenKind.SUPER) {
            let selfTy = self.getOrThrow {
                CjcjRuntimeErrorWithLocation(ErrorCode.THIS_SUPER_OUTSIDE_CLASS,
                    "`super` is not defined in the current context.", call)
            }
            let cls = (selfTy as TClass).getOrThrow {
                CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "`super` is not defined for non-class types.",
                    call)
            }
            let superCls = match (cls.superClass) {
                case Some(sc) => sc
                case None => throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR,
                    "No superclass found for `super`.", call)
            }
            let fnTy = if (let Some(rec) <- superCls.members.getRecord("init")) { //bug here: "Some": enum pattern is not matched
                (rec.ty as TFunction).getOrThrow() //bug here: undeclared identifier 'rec'
            } else {
                EMPTY_INIT_TYPE
            }
            if (fnTy.paramTypes.size != call.arguments.size) {
                throw CjcjRuntimeErrorWithLocation(
                    ErrorCode.CALL_ARG_COUNT_MISMATCH,
                    "Constructor of type `${fnTy}` for `${superCls}` expects ${fnTy.paramTypes.size} arguments, " +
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
                        "Constructor of type `${fnTy}` for `${superCls}` expects argument ${index} to be of type `${paramTy}`, " +
                            "but got `${argTy}`.",
                        call.arguments[index]
                    )
                }
            }
            return TypeManager.TUnit
        }
        return super.visit(call)
    }

    public open override func visit(decl: FuncDecl): CJType {
        if (decl.block.isNone()) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                "Function `${decl.identifier.value}` has no body.", decl)
        }
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            =>
                let fnWithTyCtx = withLocation(decl) {
                    => context.declare(funcDecl: decl)
                }
                FuncTypeChecker(
                    TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
                    funcDecl: decl,
                    retTy: Some(fnWithTyCtx.ty.returnType),
                    self: self
                ).evalBody(decl.block.getOrThrow(), decl.params)
        }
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
        context.declareType(ty: cls)
    }

    public open override func visit(decl: InterfaceDecl): Unit {
        let iface = TypeManager.getTInterface(decl)
        context.declareType(ty: iface)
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
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            => withLocation(decl) {
                => context.declare(funcDecl: decl)
            }
        }
    }

    public open override func visit(decl: ClassDecl): Unit {
        let cls = (TypeManager.getType(decl) as TClass).getOrThrow {unreachable()}
        decl
            .body
            .traverse(Stage2CustomTypeChecker(TypeManager.getType(decl), cls.isAbstract, genericNames(decl.genericParam)))
    }

    public open override func visit(decl: InterfaceDecl): Unit {
        decl.body.traverse(Stage2InterfaceChecker(TypeManager.getType(decl), genericNames(decl.genericParam)))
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
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            =>
                let fnWithTyCtx = context.getFunc(decl.identifier.value)
                FuncTypeChecker(
                    TypeContext.buildContext(decl, context, ContextLevel.Func(fnWithTyCtx)),
                    funcDecl: decl,
                    retTy: Some(fnWithTyCtx.ty.returnType),
                    self: None
                ).evalBody(decl.block.getOrThrow(), decl.params)
        }
        TypeManager.TUnit
    }

    public open override func visit(decl: ClassDecl): CJType {
        decl.body.traverse(Stage3CustomTypeChecker(TypeManager.getType(decl), genericNames(decl.genericParam)))
        TypeManager.TUnit
    }

    public open override func visit(_: InterfaceDecl): CJType {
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
    private let isAbstractClass: Bool
    private let classGenericNames: ArrayList<String>

    public Stage2CustomTypeChecker(customType: CJType, isAbstractClass: Bool, classGenericNames: ArrayList<String>) {
        this.context = customType.members
        this.isAbstractClass = isAbstractClass
        this.classGenericNames = classGenericNames
    }

    public open override func visit(body: Body): Unit {
        for (member in body.decls) {
            member.traverse(this)
        }
    }

    public open override func visit(decl: VarDecl): Unit {
        TypeManager.withGenericParams(classGenericNames) {
            =>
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
    }

    public open override func visit(decl: FuncDecl): Unit {
        let merged = mergeGenericNames(classGenericNames, decl.genericParam)
        TypeManager.withGenericParams(merged) {
            =>
                if (decl.block.isNone()) {
                    if (decl.keyword.kind == TokenKind.INIT) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                            "Instance initializer has no body.", decl)
                    } else if (!isAbstractClass) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_BODY,
                            "Method `${decl.identifier.value}` has no body.", decl)
                    } else {
                        // abstract method in abstract class is allowed
                        withLocation(decl) {
                            context.declare(funcDecl: decl)
                        }
                        return
                    }
                }
                withLocation(decl) {
                    context.declare(funcDecl: decl)
                }
        }
    }
}

public open class Stage2InterfaceChecker <: Visitor<Unit> {
    private let context: TypeContext
    private let interfaceGenericNames: ArrayList<String>

    public Stage2InterfaceChecker(customType: CJType, interfaceGenericNames: ArrayList<String>) {
        this.context = customType.members
        this.interfaceGenericNames = interfaceGenericNames
    }

    public open override func visit(body: Body): Unit {
        for (member in body.decls) {
            member.traverse(this)
        }
    }

    public open override func visit(decl: FuncDecl): Unit {
        // Interface methods may omit bodies
        let merged = mergeGenericNames(interfaceGenericNames, decl.genericParam)
        TypeManager.withGenericParams(merged) {
            => withLocation(decl) {
                context.declare(funcDecl: decl)
            }
        }
    }
}

public open class Stage3CustomTypeChecker <: TypeChecker {
    private let customType: CJType
    private let classGenericNames: ArrayList<String>

    public init(customType: CJType, classGenericNames: ArrayList<String>) {
        this(customType.members, customType, classGenericNames)
    }

    public init(context: TypeContext, customType: CJType, classGenericNames: ArrayList<String>, inLoop!: Bool = false) {
        super(context, inLoop)
        this.customType = customType
        this.classGenericNames = classGenericNames
    }

    public open override func buildNestedScopeTypeChecker(context: TypeContext, inLoop: Bool): Stage3CustomTypeChecker {
        Stage3CustomTypeChecker(context, customType, classGenericNames, inLoop: inLoop)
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
        if (decl.block.isNone()) {
            return TypeManager.TUnit
        }
        let merged = mergeGenericNames(classGenericNames, decl.genericParam)
        TypeManager.withGenericParams(merged) {
            =>
                let fnWithTyCtx = if (decl.keyword.kind == TokenKind.INIT) {
                    context.getFunc("init")
                } else {
                    context.getFunc(decl.identifier.value)
                }
                FuncTypeChecker(
                    TypeContext.buildContext(decl, TypeContext.globalContext,
                        ContextLevel.Method(fnWithTyCtx, customType.id)),
                    funcDecl: decl,
                    retTy: Some(fnWithTyCtx.ty.returnType),
                    self: Some(customType)
                ).evalBody(decl.block.getOrThrow(), decl.params)
        }
        TypeManager.TUnit
    }
}

private class MethodInfo {
    MethodInfo(public let record: TypeContextRecord, public let decl: FuncDecl, public let fnTy: TFunction,
        public let hasBody: Bool, public let isOpen: Bool) {}
}

private class TypeHierarchyAnalyzer {
    private let classDecls: ArrayList<ClassDecl> = ArrayList()
    private let interfaceDecls: ArrayList<InterfaceDecl> = ArrayList()
    private let processedClasses: HashSet<TypeId> = HashSet()
    private let processedInterfaces: HashSet<TypeId> = HashSet()
    // removed unused interfaceMethodSet to avoid generic constraints issue

    public init(program: Program) {
        for (decl in program.decls) {
            match (decl) {
                case cls: ClassDecl => classDecls.add(cls)
                case iface: InterfaceDecl => interfaceDecls.add(iface)
                case _ => {=> /* ignore other declarations */ }
            }
        }
        // no-op
    }

    public func analyze(): Unit {
        for (iface in interfaceDecls) {
            resolveInterface(iface)
        }
        for (cls in classDecls) {
            resolveClass(cls)
        }
    }

    private func resolveInterface(decl: InterfaceDecl): Unit {
        let iface = (TypeManager.getType(decl) as TInterface).getOrThrow {unreachable()}
        if (processedInterfaces.contains(iface.id)) {
            return
        }
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            =>
                let supers = ArrayList<TInterface>()
                for ((idx, typeNode) in decl.superTypes.iterator().enumerate()) {
                    let ty = TypeManager.typeNodeToType(typeNode)
                    match (ty) {
                        case cls: TClass => throw CjcjRuntimeErrorWithLocation(ErrorCode.MISPLACED_SUPERCLASS,
                            "Interface cannot extend class `${cls.name}`.", typeNode)
                        case sup: TInterface => supers.add(sup)
                        case _ => unreachable()
                    }
                }
                iface.setSuperInterfaces(supers)
                for (sup in supers) {
                    resolveInterface(TypeManager.interfaceTypeToDecl(sup))
                }

                let inherited = collectInheritedMethodsFromInterfaces(supers)
                checkInheritedConflicts(decl, inherited)
                checkInterfaceMultipleImplementations(decl, iface, inherited)
                mergeInheritedMethods(iface.members, inherited)
                processedInterfaces.add(iface.id)
        }
    }

    private func resolveClass(decl: ClassDecl): Unit {
        let cls = (TypeManager.getType(decl) as TClass).getOrThrow {unreachable()}
        if (processedClasses.contains(cls.id)) {
            return
        }
        TypeManager.withGenericParams(genericNames(decl.genericParam)) {
            =>
                let (superClass, interfaces) = resolveClassSupers(decl)
                cls.setHierarchy(superClass, interfaces)

                if (let Some(sc) <- superClass) {
                    resolveClass(TypeManager.classTypeToDecl(sc))
                }
                for (iface in interfaces) {
                    resolveInterface(TypeManager.interfaceTypeToDecl(iface))
                }

                let inheritedMethods = collectInheritedMethodsForClass(superClass, interfaces)
                let inheritedFields = collectInheritedFields(superClass)
                checkInheritedConflicts(decl, inheritedMethods)

                let overrides = analyzeOverridesAndMembers(decl, cls, inheritedMethods, inheritedFields)
                checkMultipleImplementations(decl, inheritedMethods, overrides)
                checkUnimplementedAbstract(decl, cls, inheritedMethods, overrides)

                mergeInheritedMembers(cls, inheritedMethods, inheritedFields)
                processedClasses.add(cls.id)
        }
    }

    private func resolveClassSupers(decl: ClassDecl): (?TClass, ArrayList<TInterface>) {
        var superClass: ?TClass = None
        let interfaces: ArrayList<TInterface> = ArrayList()
        for ((idx, typeNode) in decl.superTypes.iterator().enumerate()) {
            let ty = TypeManager.typeNodeToType(typeNode)
            match (ty) {
                case cls: TClass =>
                    if (idx != 0 || superClass.isSome()) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.MISPLACED_SUPERCLASS,
                            "Superclass must be listed first.", typeNode)
                    }
                    if (!cls.isOpen) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.SUPER_TYPE_NOT_EXTENSIBLE,
                            "Superclass `${cls.name}` is not extensible.", typeNode)
                    }
                    superClass = Some(cls)
                case iface: TInterface => interfaces.add(iface)
                case _ => unreachable()
            }
        }
        if (superClass.isNone() && decl.identifier.value != "Object") {
            let objType = (TypeContext.globalContext.get("Object") as TType).getOrThrow().ty
            superClass = Some((objType as TClass).getOrThrow())
        }
        (superClass, interfaces)
    }

    private func collectInheritedFields(superClass: ?TClass): HashSet<String> {
        let fields: HashSet<String> = HashSet()
        if (let Some(sc) <- superClass) {
            for ((name, record) in sc.members.variables) {
                match (record.defKind) {
                    case DefKind.Let | DefKind.Var => fields.add(name)
                    case _ => {=>}
                }
            }
        }
        fields
    }

    private func collectInheritedMethodsForClass(superClass: ?TClass, interfaces: ArrayList<TInterface>): HashMap<String,
        ArrayList<MethodInfo>> {
        let methods = HashMap<String, ArrayList<MethodInfo>>()
        if (let Some(sc) <- superClass) {
            mergeMethodMap(methods, collectMethodsFromContext(sc.members, false, sc.isAbstract))
        }
        for (iface in interfaces) {
            mergeMethodMap(methods, collectMethodsFromContext(iface.members, true, false))
        }
        methods
    }

    private func collectInheritedMethodsFromInterfaces(supers: ArrayList<TInterface>): HashMap<String, ArrayList<MethodInfo>> {
        let methods = HashMap<String, ArrayList<MethodInfo>>()
        for (iface in supers) {
            mergeMethodMap(methods, collectMethodsFromContext(iface.members, true, false))
        }
        methods
    }

    private func collectMethodsFromContext(context: TypeContext, ownerIsInterface: Bool, ownerIsAbstract: Bool): HashMap<String,
        ArrayList<MethodInfo>> {
        let map = HashMap<String, ArrayList<MethodInfo>>()
        for ((name, record) in context.variables) {
            match (record.defKind) {
                case DefKind.Func =>
                    let fnTy = (record.ty as TFunction).getOrThrow()
                    let decl = record.initialization.fnWithTyCtx.decl
                    let hasBody = decl.block.isSome()
                    let isOpen = ownerIsInterface || !hasBody || decl
                        .modifiers
                        .iterator()
                        .any({m => m.keyword.kind == TokenKind.OPEN})
                    let info = MethodInfo(record, decl, fnTy, hasBody, isOpen)
                    let list = map.get(name).getOrDefault({=> ArrayList()})
                    list.add(info)
                    map.add(name, list)
                case _ => {=>}
            }
        }
        map
    }

    private func mergeMethodMap(target: HashMap<String, ArrayList<MethodInfo>>,
        source: HashMap<String, ArrayList<MethodInfo>>): Unit {
        for ((name, list) in source) {
            let dst = target.get(name).getOrDefault({=> ArrayList()})
            for (item in list) {
                dst.add(item)
            }
            target.add(name, dst)
        }
    }

    private func mergeInheritedMethods(context: TypeContext, inherited: HashMap<String, ArrayList<MethodInfo>>): Unit {
        for ((name, list) in inherited) {
            if (!context.variables.contains(name)) {
                context.setRecord(name, list[0].record)
            }
        }
    }

    private func methodSigKey(fnTy: TFunction): String {
        fnTy.paramTypes.iterator().map {t => t.toString()}.reduce {a, b => a + "," + b}.getOrDefault({=> ""})
    }

    private func checkInheritedConflicts(node: Node, inherited: HashMap<String, ArrayList<MethodInfo>>): Unit {
        for ((name, list) in inherited) {
            let sigSet: HashSet<String> = HashSet()
            for (info in list) {
                sigSet.add(methodSigKey(info.fnTy))
            }
            if (sigSet.size > 1) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.INHERITED_FUNC_TYPE_CONFLICT,
                    "member func `${name}` has conflicting parameter lists", node)
            }
        }
    }

    private func analyzeOverridesAndMembers(decl: ClassDecl, cls: TClass,
        inherited: HashMap<String, ArrayList<MethodInfo>>, inheritedFields: HashSet<String>): HashSet<String> {
        let overridden: HashSet<String> = HashSet()
        var hasExplicitInit = false
        var explicitSuperInit = false
        let superHasParams = superInitHasParams(cls.superClass)

        for (member in decl.body.decls) {
            match (member) {
                case varDecl: VarDecl =>
                    let name = varDecl.identifier.value
                    if (inheritedFields.contains(name) || inherited.contains(name)) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF,
                            "Member `${name}` duplicates inherited member.", varDecl)
                    }
                case fnDecl: FuncDecl =>
                    let name = if (fnDecl.keyword.kind == TokenKind.INIT) {
                        "init"
                    } else {
                        fnDecl.identifier.value
                    }
                    if (fnDecl.keyword.kind == TokenKind.INIT) {
                        hasExplicitInit = true
                        let (hasSuperCall, misplacedCall) = analyzeSuperInitCall(fnDecl.block.getOrThrow())
                        if (misplacedCall.isSome()) {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.MISPLACED_SUPER_INIT_CALL,
                                "super(...) call must be the first expression in constructor.",
                                misplacedCall.getOrThrow())
                        }
                        explicitSuperInit = hasSuperCall
                        if (!hasSuperCall && superHasParams) {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.SUPER_NOT_INITIALIZED,
                                "Superclass constructor is not initialized.", decl)
                        }
                    } else {
                        if (let Some(call) <- findSuperInitCall(fnDecl.block)) {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.MISPLACED_SUPER_INIT_CALL,
                                "super(...) call is only allowed in constructors.", call)
                        }
                    }
                    if (inheritedFields.contains(name)) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF,
                            "Member func `${name}` duplicates inherited field.", fnDecl)
                    }
                    if (inherited.contains(name)) {
                        let list = inherited[name]
                        let fnTy = TypeManager.funcDeclToType(fnDecl)
                        let sig = methodSigKey(fnTy)
                        let matches: ArrayList<MethodInfo> = ArrayList()
                        for (m in list) {
                            if (methodSigKey(m.fnTy) == sig) {
                                matches.add(m)
                            }
                        }
                        if (matches.size == 0) {
                            throw CjcjRuntimeErrorWithLocation(ErrorCode.NOT_OVERRIDING,
                                "Method `${name}` does not override any inherited method.", fnDecl)
                        } else {
                            for (m in matches) {
                                if (!m.isOpen) {
                                    throw CjcjRuntimeErrorWithLocation(ErrorCode.CANNOT_OVERRIDE,
                                        "Method `${name}` overrides a non-open method.", fnDecl)
                                }
                                if (!TypeManager.isSubtype(m.fnTy.returnType, fnTy.returnType)) {
                                    let relaxed = decl.isGenericDecl || (TypeManager.isErasedGenericType(
                                        m.fnTy.returnType) && TypeManager.isErasedGenericType(fnTy.returnType))
                                    if (!relaxed) {
                                        throw CjcjRuntimeErrorWithLocation(ErrorCode.NOT_OVERRIDING,
                                            "Return type of `${name}` is not a subtype of overridden method.", fnDecl)
                                    }
                                }
                            }
                            overridden.add(name + "#" + sig)
                        }
                    } else if (fnDecl.modifiers.iterator().any({m => m.keyword.kind == TokenKind.OVERRIDE})) {
                        throw CjcjRuntimeErrorWithLocation(ErrorCode.NOT_OVERRIDING,
                            "Method `${name}` is marked override but does not override any method.", fnDecl)
                    }
                case _ => {=> /* ignore other members */ }
            }
        }

        if (!hasExplicitInit && superHasParams) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.SUPER_NOT_INITIALIZED,
                "Superclass constructor is not initialized.", decl)
        }

        cls.setInitFlags(hasExplicitInit, explicitSuperInit)
        overridden
    }

    private func superInitHasParams(superClass: ?TClass): Bool {
        if (let Some(sc) <- superClass) {
            if (let Some(rec) <- sc.members.getRecord("init")) {
                let fnTy = (rec.ty as TFunction).getOrThrow()
                return fnTy.paramTypes.size > 0
            }
        }
        false
    }

    private func analyzeSuperInitCall(block: Block): (Bool, ?CallExpr) {
        if (block.nodes.size == 0) {
            return (false, None)
        }
        var hasSuperCall = false
        var misplaced: ?CallExpr = None
        for ((idx, node) in block.nodes.iterator().enumerate()) {
            if (let call: CallExpr <- node && call.callee is ThisSuperExpr) {
                let superExpr = (call.callee as ThisSuperExpr).getOrThrow()
                if (superExpr.keyword.kind == TokenKind.SUPER) {
                    hasSuperCall = true
                    if (idx != 0) {
                        misplaced = Some(call)
                    }
                }
            }
        }
        (hasSuperCall, misplaced)
    }

    private func findSuperInitCall(block: ?Block): ?CallExpr {
        if (let Some(b) <- block) {
            for (node in b.nodes) {
                if (let call: CallExpr <- node && call.callee is ThisSuperExpr) {
                    let superExpr = (call.callee as ThisSuperExpr).getOrThrow()
                    if (superExpr.keyword.kind == TokenKind.SUPER) {
                        return Some(call)
                    }
                }
            }
        }
        None
    }

    private func checkMultipleImplementations(decl: ClassDecl, inherited: HashMap<String, ArrayList<MethodInfo>>,
        overrides: HashSet<String>): Unit {
        for ((name, list) in inherited) {
            let sig = methodSigKey(list[0].fnTy)
            var implCount = 0
            for (m in list) {
                if (m.hasBody) {
                    implCount += 1
                }
            }
            if (implCount >= 2 && !overrides.contains(name + "#" + sig)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.INHERITED_FUNC_MULTIPLE_IMPLEMENTATION,
                    "member func `${decl.identifier.value}.${name}` has multiple implementations", decl)
            }
        }
    }

    private func checkInterfaceMultipleImplementations(decl: InterfaceDecl, iface: TInterface,
        inherited: HashMap<String, ArrayList<MethodInfo>>): Unit {
        for ((name, list) in inherited) {
            var implCount = 0
            for (m in list) {
                if (m.hasBody) {
                    implCount += 1
                }
            }
            if (implCount >= 2 && !iface.members.variables.contains(name)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.INHERITED_FUNC_MULTIPLE_IMPLEMENTATION,
                    "member func `${decl.identifier.value}.${name}` has multiple implementations", decl)
            }
        }
    }

    private func checkUnimplementedAbstract(decl: ClassDecl, cls: TClass,
        inherited: HashMap<String, ArrayList<MethodInfo>>, overrides: HashSet<String>): Unit {
        if (cls.isAbstract) {
            return
        }
        for ((name, list) in inherited) {
            let sig = methodSigKey(list[0].fnTy)
            var hasImpl = false
            for (m in list) {
                if (m.hasBody) {
                    hasImpl = true
                }
            }
            if (!hasImpl && !overrides.contains(name + "#" + sig)) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.UNIMPLEMENTED_ABSTRACT_MEMBER,
                    "Class `${decl.identifier.value}` does not implement abstract member `${name}`.", decl)
            }
        }
        for (member in decl.body.decls) {
            if (let fn: FuncDecl <- member && fn.block.isNone()) {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.UNIMPLEMENTED_ABSTRACT_MEMBER,
                    "Class `${decl.identifier.value}` does not implement abstract member `${fn.identifier.value}`.",
                    decl)
            }
        }
    }

    private func mergeInheritedMembers(cls: TClass, inherited: HashMap<String, ArrayList<MethodInfo>>,
        inheritedFields: HashSet<String>): Unit {
        for (name in inheritedFields) {
            if (!cls.members.variables.contains(name)) {
                if (let Some(sc) <- cls.superClass && let Some(rec) <- sc.members.variables.get(name)) {
                    cls.members.setRecord(name, rec)
                }
            }
        }
        for ((name, list) in inherited) {
            if (!cls.members.variables.contains(name)) {
                let info = list[0]
                cls.members.setRecord(name, info.record)
            }
        }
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
        id: "panic",
        ty: TypeManager.getTFunction([TypeManager.TString], TypeManager.TNothing),
        builtIn: BuiltInValue.FnPanic,
        kind: DefKind.Func
    )
    let objDecl = ClassDecl(NodeIdManager.nextId(), ArrayList(), Token(TokenKind.CLASS, "class", Position()),
        Token(TokenKind.IDENTIFIER, "Object", Position()), Body(NodeIdManager.nextId(), ArrayList()), ArrayList(), None,
        ArrayList())
    let objType = TypeManager.getTClass(objDecl)
    objType.setModifiers(true, false)
    typeContext.declareType(ty: objType)

    typeContext.declare(
        id: "refEq",
        ty: TypeManager.getTFunction([objType, objType], TypeManager.TBool),
        builtIn: BuiltInValue.FnRefEq,
        kind: DefKind.Func
    )
    typeContext.declare(
        id: "gc",
        ty: TypeManager.getTFunction([], TypeManager.TUnit),
        builtIn: BuiltInValue.FnGc,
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
    TypeHierarchyAnalyzer(program).analyze()
    program.traverse(Stage3Checker(typeContext))
}
