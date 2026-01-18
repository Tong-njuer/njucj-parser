package cjcj.executor.types

import cjcj.executor.utils.*
import cjcj.scanner.TokenKind
import cjcj.visitor.*
import std.collection.{HashSet, HashMap}
import std.deriving.Derive

// Internally canonicalized
public class FuncDeclWithTypeContext <: ToString & Equatable<FuncDeclWithTypeContext> {
    public let ty: TFunction
    public let visibleParentVars: HashSet<String>

    FuncDeclWithTypeContext(
        public let decl: FuncDecl,
        public let typeContext: TypeContext
    ) {
        visibleParentVars = typeContext.getVisibleLocalVars()
        visibleParentVars.add(decl.identifier.value) // Add current func name for recursion
        ty = TypeManager.funcDeclToType(decl)
    }

    public func toString(): String {
        if (decl.keyword.kind == TokenKind.INIT) {
            "<Constructor init(${decl.params.iterator().map {it => it.name.value + ": " + it.paramType.prettyPrint()}.reduce {a, b => a + ", " + b} ?? ""}) at ${getPosition(decl).toString()}>"
        } else {
            "<Function ${decl.identifier.value}(${decl.params.iterator().map {it => it.name.value + ": " + it.paramType.prettyPrint()}.reduce {a, b => a + ", " + b} ?? ""}) at ${getPosition(decl).toString()}>"
        }
    }

    public operator func ==(other: FuncDeclWithTypeContext): Bool {
        refEq(this, other)
    }
}

public enum DefKind {
    | Let
    | Var
    | Func
    | Param
    | Type
}

public enum InitializationStatus {
    | Uninitialized
    | ValueInitialized
    | NormalFunc(FuncDeclWithTypeContext)
    | BuiltIn(BuiltInValue)
    | Type

    public prop initialized: Bool {
        get() {
            match (this) {
                case Uninitialized => false
                case _ => true
            }
        }
    }

    public prop fnWithTyCtx: FuncDeclWithTypeContext {
        get() {
            match (this) {
                case NormalFunc(fnWithTyCtx) => fnWithTyCtx
                case _ => throw Exception("Not a normal function.")
            }
        }
    }

    public static func ofVar(initialized: Bool): InitializationStatus {
        if (initialized) {
            ValueInitialized
        } else {
            Uninitialized
        }
    }
}

public class TypeContextRecord {
    TypeContextRecord(
        public let defKind: DefKind,
        public let level: ContextLevel,
        public let ty: CJType,
        var initialization_: InitializationStatus
    ) {}

    public prop mutable: Bool {
        get() {
            match (defKind) {
                case DefKind.Var => true
                case _ => false
            }
        }
    }

    public prop initialization: InitializationStatus {
        get() {
            initialization_
        }
    }

    public prop initialized: Bool {
        get() {
            initialization_.initialized
        }
    }

    public prop fnWithTyCtx: FuncDeclWithTypeContext {
        get() {
            initialization_.fnWithTyCtx
        }
    }
}

@Derive[Equatable, ToString]
public enum ContextLevel {
    | Global
    | Main
    | Func(FuncDeclWithTypeContext)
    | CustomType(TypeId)
    | Method(FuncDeclWithTypeContext, TypeId)
    | Expr(ContextLevel)

    public static func makeExpr(level: ContextLevel): ContextLevel {
        match (level) {
            case Expr(inner) => Expr(inner)
            case _ => Expr(level)
        }
    }

    public func isCustomType(): Bool {
        match (this) {
            case CustomType(_) => true
            case _ => false
        }
    }
}

public class TypeContext {
    private static let contexts = HashMap<Node, TypeContext>()
    public static let globalContext = TypeContext()

    public static func getContext(n: Node): TypeContext {
        if (n is Program) {
            globalContext
        } else {
            contexts[n]
        }
    }

    public static func buildContext(typeId: TypeId): TypeContext {
        TypeContext(globalContext, CustomType(typeId))
    }

    public static func buildContext(n: Node, parent: TypeContext, level: ContextLevel): TypeContext {
        let context = TypeContext(parent, level)
        contexts[n] = context
        context
    }

    public static func resetForTests(): Unit {
        contexts.clear()
        globalContext.variables.clear()
        globalContext.visibleParentVars.clear()
    }

    public let variables = HashMap<String, TypeContextRecord>()
    public let visibleParentVars: HashSet<String>
    public let parent: ?TypeContext
    public let level: ContextLevel

    public func capitalVarHint() {
        match (level) {
            case Global => "Global"
            case CustomType(_) => "Memeber"
            case Main | Func(_) | Expr(_) | Method(_, _) => "Local"
        }
    }

    public func varHint() {
        match (level) {
            case Global => "global"
            case CustomType(_) => "memeber"
            case Main | Func(_) | Expr(_) | Method(_, _) => "local"
        }
    }

    private init() {
        parent = None
        level = Global
        visibleParentVars = HashSet()
    }

    private init(parent: TypeContext, level: ContextLevel) {
        this.parent = Some(parent)
        this.level = level
        this.visibleParentVars = HashSet()
        this.visibleParentVars.add(all: parent.variables.keys())
    }

    public func declare(ty!: TClass) {
        let id = ty.name
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF, "Type `${id}` is already declared.")
        }
        variables.add(id, TypeContextRecord(DefKind.Type, level, TypeManager.getTType(ty), InitializationStatus.Type))
    }

    public func declareType(ty!: CJType): Unit {
        let id = ty.toString()
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF, "Type `${id}` is already declared.")
        }
        variables.add(id, TypeContextRecord(DefKind.Type, level, TypeManager.getTType(ty), InitializationStatus.Type))
    }

    public func declare(id!: String, ty!: CJType, hasInitializer!: Bool, kind!: DefKind): Unit {
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF,
                "${capitalVarHint()} variable/function `${id}` is already declared.")
        }
        variables.add(id, TypeContextRecord(kind, level, ty, InitializationStatus.ofVar(hasInitializer)))
    }

    public func declare(funcDecl!: FuncDecl): FuncDeclWithTypeContext {
        let id = if (funcDecl.keyword.kind == TokenKind.INIT) {
            "init"
        } else {
            funcDecl.identifier.value
        }
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF,
                "${capitalVarHint()} variable/function `${id}` is already declared.")
        }
        let fnWithTyCtx = FuncDeclWithTypeContext(funcDecl, this)
        variables.add(id,
            TypeContextRecord(DefKind.Func, level, fnWithTyCtx.ty, InitializationStatus.NormalFunc(fnWithTyCtx)))
        fnWithTyCtx
    }

    public func declare(id!: String, ty!: CJType, builtIn!: BuiltInValue, kind!: DefKind): Unit {
        if (variables.contains(id)) {
            throw CjcjRuntimeError(ErrorCode.DUPLICATED_DEF,
                "${capitalVarHint()} variable/function `${id}` is already declared.")
        }
        variables.add(id, TypeContextRecord(kind, level, ty, InitializationStatus.BuiltIn(builtIn)))
    }

    public func setRecord(id: String, record: TypeContextRecord): Unit {
        variables.add(id, record)
    }

    private func getRecordFromParent(id: String): ?TypeContextRecord {
        if (let Some(p) <- parent) {
            if (visibleParentVars.contains(id)) {
                Some(p.variables.get(id).getOrThrow()) // assert variable exists
            } else if (p.level == ContextLevel.Global) {
                p.getRecord(id)
            } else if (let Method(_, typeId) <- p.level && let Some(record) <- p.getRecordFromInstance(id, typeId)) {
                Some(record)
            } else {
                p.getRecordFromParent(id)
            }
        } else {
            None
        }
    }

    private func getRecordFromInstance(id: String, typeId: TypeId): ?TypeContextRecord {
        let cls = (TypeManager.getType(typeId) as TClass).getOrThrow()
        cls.members.getRecord(id)
    }

    public func getRecord(id: String): ?TypeContextRecord {
        if (let Some(record) <- variables.get(id)) {
            Some(record)
        } else if (let Method(_, typeId) <- level && let Some(record) <- getRecordFromInstance(id, typeId)) {
            Some(record)
        } else if (let Some(record) <- getRecordFromParent(id)) {
            if (record.level != ContextLevel.Global && record.level != level && ContextLevel.Expr(record.level) != level &&
                !record.level.isCustomType() && record.mutable) {
                throw CjcjRuntimeError(
                    ErrorCode.FUNC_USE_MUTABLE_NONLOCAL,
                    "Cannot access mutable nonlocal variable `${id}` in nested function."
                )
            }
            Some(record)
        } else {
            None
        }
    }

    public func getFunc(id: String): FuncDeclWithTypeContext {
        getRecord(id).getOrThrow {
            Exception("Function `${id}` is not declared.")
        }.initialization.fnWithTyCtx
    }

    public func getBuiltIn(id: String): BuiltInValue {
        match (getRecord(id).getOrThrow {
            Exception("Built-in ${varHint()} variable/function `${id}` is not declared.")
        }.initialization) {
            case BuiltIn(builtIn) => builtIn
            case _ => throw Exception("`${id}` is not a built-in ${varHint()}.")
        }
    }

    public func get(id: String): CJType {
        let record = getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "${capitalVarHint()} variable/function `${id}` is not declared.")
        }
        record.ty
    }

    public func set(id: String, ty: CJType): Unit {
        let record = getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR, "${capitalVarHint()} variable `${id}` is not declared.")
        }
        if (!record.mutable && record.initialized) {
            throw CjcjRuntimeError(ErrorCode.ASSIGN_IMMUT_DECL,
                "${capitalVarHint()} variable `${id}` is immutable and cannot be reassigned.")
        }
        if (!TypeManager.isSubtype(record.ty, ty)) {
            throw CjcjRuntimeError(ErrorCode.ASSIGN_TYPE_MISMATCH,
                "Cannot assign value of type `${ty}` to ${varHint()} variable `${id}` of type `${record.ty}`.")
        }
    }

    func getVisibleLocalVars(): HashSet<String> {
        let vars = HashSet<String>()
        vars.add(all: variables.keys())
        return vars
    }
}
