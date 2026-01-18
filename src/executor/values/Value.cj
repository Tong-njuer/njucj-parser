package cjcj.executor.values

import cjcj.executor.types.{CJType, FuncDeclWithTypeContext}
import cjcj.executor.utils.*

// Internally canonicalized
public class FuncDeclWithContext <: ToString & Equatable<FuncDeclWithContext> {
    FuncDeclWithContext(
        public let declWithTyCtx: FuncDeclWithTypeContext,
        public let context: Context
    ) {}

    public func toString(): String {
        declWithTyCtx.toString()
    }

    public operator func ==(other: FuncDeclWithContext): Bool {
        refEq(this, other)
    }
}

public enum FuncValue <: ToString {
    | Normal(FuncDeclWithContext)
    | BuiltIn(String, (?Value, Array<Value>) -> Value)

    public func toString(): String {
        match (this) {
            case Normal(decl) => decl.toString()
            case BuiltIn(name, _) => "<Built-in Function ${name}>"
        }
    }
}

public enum Value <: ToString {
    | VInteger(Int64)
    | VString(String)
    | VBoolean(Bool)
    | VUnit
    | VFunc(FuncValue, ?Value)
    | VObject(ObjectInstance)
    | VOption(?Value)

    public func toString(): String {
        toValueString()
    }

    public func toValueString(): String {
        match (this) {
            case VInteger(i) => i.toString()
            case VString(s) => "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
            case VBoolean(b) => b.toString()
            case VUnit => "()"
            case VFunc(f, None) => f.toString()
            case VFunc(f, Some(v)) => v.toValueString() + "." + f.toString()
            case VObject(obj) => "<Object of type ${obj.ty}>"
            case VOption(Some(v)) => "Some(" + v.toValueString() + ")"
            case VOption(None) => "None"
        }
    }

    public func toPrintedString(): String {
        match (this) {
            case VInteger(i) => i.toString()
            case VString(s) => s
            case VBoolean(b) => b.toString()
            case VUnit => "()"
            case VFunc(f, None) => f.toString()
            case VFunc(f, Some(v)) => v.toValueString() + "." + f.toString()
            case VObject(obj) => "<Object of type ${obj.ty}>"
            case VOption(Some(v)) => "Some(" + v.toPrintedString() + ")"
            case VOption(None) => "None"
        }
    }

    static func from(v: Int64): Value {
        VInteger(v)
    }
    static func from(v: String): Value {
        VString(v)
    }
    static func from(v: Bool): Value {
        VBoolean(v)
    }
    static func from(_: Unit): Value {
        VUnit
    }

    public func castBooleanOrThrow(): Bool {
        match (this) {
            case VBoolean(b) => return b
            case _ => unreachable()
        }
    }
}
