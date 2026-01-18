package cjcj.executor.types

import std.deriving.Derive
import std.collection.ArrayList

@Derive[Equatable, Hashable, ToString]
public struct TypeId {
    TypeId(let value: Int64) {}

    public func getType(): CJType {
        TypeManager.getType(this)
    }
}

// `Type`s are canonicalized by `TypeManager`
public abstract class CJType <: ToString & Equatable<CJType> & Hashable {
    public let members: TypeContext
    private var name: ?String = None

    // `id` is only for hash code computation and should be unique for each Type instance
    CJType(let id: TypeId) {
        members = TypeContext.buildContext(id)
    }

    init(id: TypeId, name: String) {
        this(id)
        this.name = Some(name)
    }

    public operator func ==(other: CJType): Bool {
        refEq(this, other)
    }

    public func hashCode(): Int64 {
        id.value
    }

    public func toString(): String {
        match (name) {
            case Some(s) => s
            case None =>
                let s = getName()
                name = Some(s)
                s
        }
    }

    protected open func getName(): String {
        throw Exception("Subclasses should either provide name at construction or override getName()")
    }
}

public enum BasicTypeKind {
    | TInvalid
    | TInt64
    | TString
    | TBool
    | TUnit
    | TNothing
    | TAny
    | TOptionNone

    public func getId(): Int64 {
        match (this) {
            case TInvalid => 0
            case TInt64 => 1
            case TString => 2
            case TBool => 3
            case TUnit => 4
            case TNothing => 5
            case TAny => 6
            case TOptionNone => 7
        }
    }

    public func toString(): String {
        match (this) {
            case TInvalid => "Invalid"
            case TInt64 => "Int64"
            case TString => "String"
            case TBool => "Bool"
            case TUnit => "Unit"
            case TNothing => "Nothing"
            case TAny => "Any"
            case TOptionNone => "?T"
        }
    }
}

public class TBasic <: CJType {
    TBasic(public let kind: BasicTypeKind) {
        super(TypeId(kind.getId()), kind.toString())
    }
}

public class TFunction <: CJType {
    TFunction(id: TypeId, public let paramTypes: Array<CJType>, public let returnType: CJType) {
        super(id)
    }

    protected override func getName(): String {
        "(${paramTypes.iterator().map {t => t.toString()}.reduce {a, b => a + ", " + b}.getOrDefault {=> ""}}) -> ${returnType.toString()}"
    }
}

public class TOption <: CJType {
    TOption(id: TypeId, public let valueType: CJType) {
        super(id)
    }

    protected override func getName(): String {
        "Option<${valueType.toString()}>"
    }
}

public class TClass <: CJType {
    private var superClass_: ?TClass = None
    private var interfaces_: ArrayList<TInterface> = ArrayList()
    private var isOpen_: Bool = false
    private var isAbstract_: Bool = false
    private var hasExplicitInit_: Bool = false
    private var explicitSuperInit_: Bool = false

    TClass(id: TypeId, name: String) {
        super(id, name)
    }

    public func setHierarchy(superClass: ?TClass, interfaces: ArrayList<TInterface>): Unit {
        superClass_ = superClass
        interfaces_ = interfaces
    }

    public func setModifiers(isOpen: Bool, isAbstract: Bool): Unit {
        isOpen_ = isOpen
        isAbstract_ = isAbstract
    }

    public func setInitFlags(hasExplicitInit: Bool, explicitSuperInit: Bool): Unit {
        hasExplicitInit_ = hasExplicitInit
        explicitSuperInit_ = explicitSuperInit
    }

    public prop name: String {
        get() {
            toString()
        }
    }

    public prop superClass: ?TClass {
        get() {
            superClass_
        }
    }

    public prop interfaces: ArrayList<TInterface> {
        get() {
            interfaces_
        }
    }

    public prop isOpen: Bool {
        get() {
            isOpen_
        }
    }

    public prop isAbstract: Bool {
        get() {
            isAbstract_
        }
    }

    public prop hasExplicitInit: Bool {
        get() {
            hasExplicitInit_
        }
    }

    public prop explicitSuperInit: Bool {
        get() {
            explicitSuperInit_
        }
    }
}

public class TInterface <: CJType {
    private var superInterfaces_: ArrayList<TInterface> = ArrayList()

    TInterface(id: TypeId, name: String) {
        super(id, name)
    }

    public func setSuperInterfaces(supers: ArrayList<TInterface>): Unit {
        superInterfaces_ = supers
    }

    public prop superInterfaces: ArrayList<TInterface> {
        get() {
            superInterfaces_
        }
    }
}

public class TType <: CJType {
    TType(id: TypeId, public let ty: CJType) {
        super(id)
    }

    protected override func getName(): String {
        "Type<${ty.toString()}>"
    }
}
