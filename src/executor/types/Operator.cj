package cjcj.executor.types

import cjcj.executor.utils.*
import cjcj.scanner.TokenKind

public func opTypeArithmetic(x: CJType, y: CJType, op: TokenKind): CJType {
    if (TypeManager.isSubtype(TypeManager.TInt64, x) && TypeManager.isSubtype(TypeManager.TInt64, y)) {
        TypeManager.TInt64
    } else if (op == TokenKind.ADD && TypeManager.isSubtype(TypeManager.TString, x) && TypeManager.isSubtype(
        TypeManager.TString, y)) {
        TypeManager.TString
    } else if (op == TokenKind.MUL && ((TypeManager.isSubtype(TypeManager.TString, x) && TypeManager.isSubtype(
        TypeManager.TInt64, y)) || (TypeManager.isSubtype(TypeManager.TInt64, x) && TypeManager.isSubtype(
        TypeManager.TString, y)))) {
        TypeManager.TString
    } else {
        match (op) {
            case TokenKind.ADD => throw CjcjRuntimeError(ErrorCode.ADD_TYPE_MISMATCH,
                "Can't add values of types: left = ${x}, right = ${y}")
            case TokenKind.SUB => throw CjcjRuntimeError(ErrorCode.SUB_TYPE_MISMATCH,
                "Can't sub values of types: left = ${x}, right = ${y}")
            case TokenKind.MUL => throw CjcjRuntimeError(ErrorCode.MUL_TYPE_MISMATCH,
                "Can't multiply values of types: left = ${x}, right = ${y}")
            case TokenKind.DIV => throw CjcjRuntimeError(ErrorCode.DIV_TYPE_MISMATCH,
                "Can't divide values of types: left = ${x}, right = ${y}")
            case TokenKind.MOD => throw CjcjRuntimeError(ErrorCode.MOD_TYPE_MISMATCH,
                "Can't mod values of types: left = ${x}, right = ${y}")
            case TokenKind.EXP => throw CjcjRuntimeError(ErrorCode.EXP_TYPE_MISMATCH,
                "Can't exponentiate values of types: left = ${x}, right = ${y}")
            case _ => throw Exception("Unknown arithmetic operator: ${op}")
        }
    }
}

public func opTypeCompare(x: CJType, y: CJType, op: TokenKind): CJType {
    if (x == y) {
        if (x == TypeManager.TInt64 || x == TypeManager.TString || ((op == TokenKind.EQUAL || op == TokenKind.NOTEQ) && (x ==
            TypeManager.TBool || x == TypeManager.TUnit))) {
            return TypeManager.TBool
        }
    } else if (x == TypeManager.TNothing || y == TypeManager.TNothing) {
        return TypeManager.TBool
    }
    match (op) {
        case TokenKind.LT | TokenKind.LE | TokenKind.GT | TokenKind.GE => throw CjcjRuntimeError(
            ErrorCode.CMP_TYPE_MISMATCH, "Can't compare these two types left = ${x}, right = ${y}")
        case TokenKind.EQUAL => throw CjcjRuntimeError(ErrorCode.EQ_TYPE_MISMATCH,
            "Can't compare these two types for equality: left = ${x}, right = ${y}")
        case TokenKind.NOTEQ => throw CjcjRuntimeError(ErrorCode.NEQ_TYPE_MISMATCH,
            "Can't compare these two types for inequality: left = ${x}, right = ${y}")
        case _ => throw Exception("Unknown comparison operator: ${op}")
    }
}

public func opTypeUnary(x: CJType, op: TokenKind) {
    match (op) {
        case TokenKind.NOT =>
            if (!TypeManager.isSubtype(TypeManager.TBool, x)) {
                throw CjcjRuntimeError(ErrorCode.NOT_TYPE_MISMATCH, "Can't apply NOT operator to value: ${x}")
            }
        case TokenKind.SUB =>
            if (!TypeManager.isSubtype(TypeManager.TInt64, x)) {
                throw CjcjRuntimeError(ErrorCode.NEG_TYPE_MISMATCH, "Can't apply NEGATE operator to value: ${x}")
            }
        case _ => throw Exception("Unknown unary operator: ${op}")
    }
    x
}
