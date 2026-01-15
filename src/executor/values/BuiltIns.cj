package cjcj.executor.values

import cjcj.executor.types.BuiltInValue
import cjcj.executor.utils.*

extend BuiltInValue {
    public func toValue(self: ?Value): Value {
        match (this) {
            case BuiltInValue.FnPrintln => Value.VFunc(FuncValue.BuiltIn("println", builtin_println), self)
            case BuiltInValue.FnSome => Value.VFunc(FuncValue.BuiltIn("Some", builtin_Some), self)
            case BuiltInValue.ValNone => Value.VOption(None)
            case BuiltInValue.FnIsSome => Value.VFunc(FuncValue.BuiltIn("isSome", builtin_isSome), self)
            case BuiltInValue.FnIsNone => Value.VFunc(FuncValue.BuiltIn("isNone", builtin_isNone), self)
            case BuiltInValue.FnGetOrThrow => Value.VFunc(FuncValue.BuiltIn("getOrThrow", builtin_getOrThrow), self)
        }
    }
}

func builtin_println(_: ?Value, args: Array<Value>): Value {
    println(args[0].toPrintedString())
    Value.VUnit
}

func builtin_Some(_: ?Value, args: Array<Value>): Value {
    Value.VOption(Some(args[0]))
}

func builtin_isSome(self: ?Value, _: Array<Value>): Value {
    match (self) {
        case Some(Value.VOption(Some(_))) => Value.VBoolean(true)
        case Some(Value.VOption(None)) => Value.VBoolean(false)
        case _ => unreachable()
    }
}

func builtin_isNone(self: ?Value, _: Array<Value>): Value {
    match (self) {
        case Some(Value.VOption(Some(_))) => Value.VBoolean(false)
        case Some(Value.VOption(None)) => Value.VBoolean(true)
        case _ => unreachable()
    }
}

func builtin_getOrThrow(self: ?Value, _: Array<Value>): Value {
    match (self) {
        case Some(Value.VOption(Some(v))) => v
        case Some(Value.VOption(None)) => throw CjcjRuntimeError(ErrorCode.OPTION_IS_NONE,
            "Called getOrThrow on None Option")
        case _ => unreachable()
    }
}
