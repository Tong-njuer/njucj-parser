package cjcj.executor.values

import cjcj.executor.types.*
import cjcj.executor.utils.*
import cjcj.visitor.{Program, VarDecl, FuncDecl, MainDecl, ClassDecl}
import std.collection.*

class ContextRecord {
    ContextRecord(
        public let typeRecord: TypeContextRecord,
        public var value: ?Value
    ) {}

    public prop defKind: DefKind {
        get() {
            typeRecord.defKind
        }
    }

    public prop level: ContextLevel {
        get() {
            typeRecord.level
        }
    }

    public prop ty: CJType {
        get() {
            typeRecord.ty
        }
    }

    public prop mutable: Bool {
        get() {
            match (defKind) {
                case DefKind.Var => true
                case _ => false
            }
        }
    }
}

public class Context {
    public static let globalContext: Context = Context(TypeContext.globalContext)

    public static func resetForTests(): Unit {
        globalContext.variables.clear()
        globalContext.thisVar = None
    }

    private let variables = HashMap<String, ContextRecord>()
    private let parent: ?Context
    public let template: TypeContext
    private var thisVar: ?Value = None

    prop visibleParentVars: HashSet<String> {
        get() {
            template.visibleParentVars
        }
    }

    prop self: ?Value {
        get() {
            if (let Some(s) <- thisVar) {
                Some(s)
            } else if (let CustomType(ty) <- template.level) {
                Some(Value.VObject(ObjectInstance((TypeManager.getType(ty) as TClass).getOrThrow(), this)))
            } else {
                None
            }
        }
    }

    private init(template: TypeContext) {
        this.parent = None
        this.template = template
    }

    public init(parent: Context, template: TypeContext) {
        this.parent = Some(parent)
        this.template = template
        if (template.parent.isNone() || !refEq(parent.template, template.parent.getOrThrow())) {
            throw Exception(
                "parent mismatch: parent's template is not template's parent: ${parent.template.level} vs ${template.parent?.level}")
        }
        syncBuiltIns()
    }

    public init(declWithCtx: FuncDeclWithContext) {
        this(declWithCtx.context, TypeContext.getContext(declWithCtx.declWithTyCtx.decl))
    }

    func syncBuiltIns(): Unit {
        for ((name, record) in template.variables) {
            if (let DefKind.Func <- record.defKind && let InitializationStatus.BuiltIn(builtInValue) <- record
                .initialization) {
                variables.add(name, ContextRecord(record, builtInValue.toValue(self)))
            }
        }
    }

    public func syncFuncsForObject(): Unit {
        for ((name, record) in template.variables) {
            if (let DefKind.Func <- record.defKind && let InitializationStatus.NormalFunc(fnWithTyCtx) <- record
                .initialization) {
                variables.add(name,
                    ContextRecord(record,
                        Value.VFunc(FuncValue.Normal(FuncDeclWithContext(fnWithTyCtx, globalContext)), self)))
            }
        }
    }

    public func declare(id!: String, value!: ?Value): Unit {
        variables.add(id, ContextRecord(template.getRecord(id).getOrThrow(), value))
    }

    public func declareThis(value: Value): Unit {
        thisVar = Some(value)
    }

    public func parentContext(): ?Context {
        parent
    }

    public func collectValues(): ArrayList<Value> {
        let values: ArrayList<Value> = ArrayList()
        for ((_, record) in variables) {
            if (let Some(v) <- record.value) {
                values.add(v)
            }
        }
        if (let Some(v) <- thisVar) {
            values.add(v)
        }
        values
    }

    public func getThis(): Value {
        if (let Some(self) <- thisVar) {
            self
        } else if (let Some(p) <- parent) {
            p.getThis()
        } else {
            throw Exception("`this` is not defined in the current context")
        }
    }

    public func declareFunc(id: String): Unit {
        let typeRecord = template.getRecord(id).getOrThrow()
        variables.add(id,
            ContextRecord(typeRecord,
                Value.VFunc(FuncValue.Normal(FuncDeclWithContext(typeRecord.initialization.fnWithTyCtx, this)), None)))
    }

    private func getRecordFromParent(id: String): ?ContextRecord {
        if (let Some(p) <- parent) {
            if (visibleParentVars.contains(id)) {
                Some(p.variables.get(id).getOrThrow { // assert variable exists
                    Exception("Var ${id} defined in type context but not value context")
                })
            } else if (p.template.level == ContextLevel.Global) {
                p.getRecord(id)
            } else if (let Method(_, _) <- p.template.level && let Some(record) <- p.getRecordFromInstance(id,
                p.getThis())) {
                Some(record)
            } else {
                p.getRecordFromParent(id)
            }
        } else {
            None
        }
    }

    private func getRecordFromInstance(id: String, self: Value): ?ContextRecord {
        if (let Value.VObject(obj) <- self) {
            obj.context.getRecord(id)
        } else {
            unreachable()
        }
    }

    private func getRecord(id: String): ?ContextRecord {
        if (let Some(record) <- variables.get(id)) {
            Some(record)
        } else if (let Method(_, _) <- template.level && let Some(record) <- getRecordFromInstance(id, getThis())) {
            Some(record)
        } else if (let Some(record) <- getRecordFromParent(id)) {
            Some(record)
        } else {
            None
        }
    }

    public func get(id: String): Value {
        // We still have to check this because we are not handling all possiblities statically
        // e.g. calling a function/creating an object in global var initializer
        getRecord(id).getOrThrow {
            CjcjRuntimeError(ErrorCode.UNDEFINED_VAR,
                "${template.capitalVarHint()} variable `${id}` is not declared yet.")
        }.value.getOrThrow {
            CjcjRuntimeError(ErrorCode.UNINITIALIZED_VAR,
                "${template.capitalVarHint()} variable `${id}` is not initialized.")
        }
    }

    public func set(id: String, value: Value): Unit {
        // Due to the same reason as get, we have to check this
        let record = getRecord(id).getOrThrow({
            => CjcjRuntimeError(ErrorCode.UNDEFINED_VAR,
                "${template.capitalVarHint()} variable `${id}` is not declared yet.")
        })
        if (!record.mutable && record.value.isSome()) {
            throw CjcjRuntimeError(ErrorCode.ASSIGN_IMMUT_VAR,
                "${template.capitalVarHint()} variable `${id}` is immutable and cannot be reassigned.")
        }
        record.value = value
    }

    public func tryGet(id: String): ?Value {
        getRecord(id)?.value ?? None
    }

    public func checkInitialized(): Unit {
        for ((name, record) in this.variables) {
            if (record.value.isNone()) {
                let customType = TypeManager.getType(if (let ContextLevel.CustomType(id) <- template.level) {
                    id
                } else {
                    unreachable()
                })
                throw CjcjRuntimeErrorWithLocation(
                    ErrorCode.MEMBER_NOT_INITIALIZED_AFTER_INIT,
                    "Member variable `${name}` of class `${customType}` is not initialized in constructor.",
                    TypeManager.classTypeToDecl(customType)
                )
            }
        }
    }
}

public func collectTopLevelContext(program: Program): (Context, MainDecl) {
    typeCheck(program)

    let context = Context.globalContext
    context.syncBuiltIns()

    var mainDecl: ?MainDecl = None
    let varDecls: ArrayList<VarDecl> = ArrayList()
    let funcDecls: ArrayList<FuncDecl> = ArrayList()
    let classDecls: ArrayList<ClassDecl> = ArrayList()
    let globalEval = Evaluator(context)
    for (decl in program.decls) {
        match (decl) {
            case varDecl: VarDecl => varDecls.add(varDecl)
            case funcDecl: FuncDecl => funcDecls.add(funcDecl)
            case mainDecl_: MainDecl => mainDecl = mainDecl_
            case classDecl: ClassDecl => classDecls.add(classDecl)
            case _ => unreachable()
        }
    }
    for (decl in funcDecls) {
        context.declareFunc(decl.identifier.value)
    }
    for (decl in varDecls) {
        globalEval.visit(decl)
    }
    (context, mainDecl.getOrThrow())
}
