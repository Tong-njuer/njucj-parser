package cjcj.executor.utils

import cjcj.visitor.*
import std.deriving.Derive

@Derive[ToString]
public enum ErrorCode {
    | ADD_TYPE_MISMATCH // 加法两侧类型不受支持。
    | ADD_OVERFLOW // 整数加法结果超出 `Int64` 表示范围。
    | SUB_TYPE_MISMATCH // 减法两侧类型不受支持。
    | SUB_OVERFLOW // 整数减法结果超出 `Int64` 表示范围。
    | MUL_TYPE_MISMATCH // 乘法两侧类型不受支持。
    | MUL_OVERFLOW // 整数乘法结果超出 `Int64` 表示范围。
    | DIV_TYPE_MISMATCH // 除法两侧类型不受支持。
    | DIV_BY_ZERO // 整数除法的除数为 0。
    | MOD_TYPE_MISMATCH // 取余两侧类型不受支持。
    | MOD_BY_ZERO // 取余运算的除数为 0。
    | EXP_NEGATIVE_POWER // 指数为负数的幂运算不被支持。
    | EXP_OVERFLOW // 幂运算结果超出 `Int64` 表示范围。
    | EXP_TYPE_MISMATCH // 幂运算两侧类型不受支持。
    | CMP_TYPE_MISMATCH // 比较运算两侧的类型不受支持。
    | EQ_TYPE_MISMATCH // 比较两个不一样的类型。
    | NEQ_TYPE_MISMATCH // 比较两个不一样的类型。
    | AND_TYPE_MISMATCH // 在计算中遇到逻辑与的任一操作数不是 `Bool`。
    | OR_TYPE_MISMATCH // 在计算中遇到逻辑或的任一操作数不是 `Bool`。
    | NOT_TYPE_MISMATCH // 逻辑非的操作数不是 `Bool`。
    | NEG_TYPE_MISMATCH // 一元取负的操作数不是 `Int64`。
    | NEG_OVERFLOW // 一元取负运算发生溢出。
    | IF_TYPE_MISMATCH // if 条件表达式的结果不是 `Bool`。
    | WHILE_TYPE_MISMATCH // while 条件表达式的结果不是 `Bool`。
    | BREAK_OUTSIDE_LOOP // 在非循环体内使用 `break`。
    | CONTINUE_OUTSIDE_LOOP // 在非循环体内使用 `continue`.
    | ASSIGN_IMMUT_VAR // 试图给 `let` 定义的不可变变量赋值。
    | ASSIGN_TYPE_MISMATCH // 试图给变量赋值成不同的类型。
    | UNDEFINED_VAR // 试图使用未定义的变量。
    | DUPLICATED_DEF // 试图在同一静态作用域内定义同名变量。
    | DEF_TYPE_MISMATCH // 变量定义时，赋值的类型与声明的类型不匹配。
    | UNINITIALIZED_VAR // 试图读取未初始化的变量的值。
    | GLOBAL_NO_INITIALIZER // 全局变量定义时缺少初始化表达式。
    | FUNC_MISSING_RETURN_TYPE // 函数定义中省略了返回类型。
    | FUNC_MISSING_BODY // 函数定义中缺少函数体。
    | CALLEE_NOT_FUNCTION // 试图调用一个非函数值。
    | CALL_ARG_COUNT_MISMATCH // 函数调用时传入的参数数量与函数定义不符。
    | CALL_ARG_TYPE_MISMATCH // 函数调用时实参类型与形参类型不匹配。
    | FUNC_USE_MUTABLE_NONLOCAL // 试图访问可变非局部变量。
    | FUNC_RETURN_TYPE_MISMATCH // 函数返回值类型与声明的返回类型不匹配。
    | OPTION_IS_NONE // 试图在一个值为 None 的 Option 上调用 getOrThrow。
    | THIS_SUPER_OUTSIDE_CLASS // 在类方法外使用了 this 或 super 关键字。
    | INDEX_BASE_TYPE_MISMATCH // 试图对非元组类型进行索引操作。
    | MEMBER_NOT_INITIALIZED_AFTER_INIT // 构造函数执行完毕后，类的成员变量未被初始化。
    | ASSIGN_IMMUT_DECL // 试图给带有初始化表达式的通过 `let` 定义的不可变变量或函数、类赋值。
    | SUPER_TYPE_NOT_EXTENSIBLE // 子类或接口继承了不可继承的类型。
    | MISPLACED_SUPERCLASS // 继承列表中类类型不在首位。
    | UNIMPLEMENTED_ABSTRACT_MEMBER // 子类未实现抽象成员函数。
    | NOT_OVERRIDING // 成员函数未正确覆盖父类/接口成员函数。
    | CANNOT_OVERRIDE // 尝试覆盖不可覆盖的成员函数。
    | INHERITED_FUNC_TYPE_CONFLICT // 继承的同名成员函数参数列表冲突。
    | INHERITED_FUNC_MULTIPLE_IMPLEMENTATION // 继承的同名成员函数有多个实现。
    | INIT_ABSTRACT_CLASS // 试图实例化抽象类。
    | SUPER_NOT_INITIALIZED // 子类构造器未首先调用父类构造器且父类构造器带参。
    | MISPLACED_SUPER_INIT_CALL // super(...) 调用不在构造器首个表达式位置或位置非法。
    | RUNTIME_PANIC // 调用 panic(msg) 触发运行时错误。
}

public open class CjcjRuntimeError <: Exception {
    public CjcjRuntimeError(public let code: ErrorCode, public let extraMessage: String) {}
}

public class CjcjRuntimeErrorWithLocation <: Exception {
    public CjcjRuntimeErrorWithLocation(
        public let code: ErrorCode,
        public let extraMessage: String,
        public let node: Node
    ) {
    }

    public override func toString(): String {
        "Error at line ${getPosition(node).line}: [${code.toString()[10..]}]: ${extraMessage}" // [10..] removes "ErrorCode."
    }
}

public func withLocation<T>(node: Node, work: () -> T): T {
    try {
        work()
    } catch (e: CjcjRuntimeError) {
        throw CjcjRuntimeErrorWithLocation(e.code, e.extraMessage, node)
    }
}

public func unreachable(): Nothing {
    throw Exception("unreachable reached")
}
