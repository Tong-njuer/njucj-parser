package cjcj.executor.types

import std.deriving.Derive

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
    TClass(id: TypeId, name: String) {
        super(id, name)
    }

    public prop name: String {
        get() {
            toString()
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
