package cjcj.executor.types

import cjcj.executor.utils.*
import cjcj.visitor.*

class LValue {
    LValue(public let context!: TypeContext, public let name!: String) {}
}

class LValueTypeChecker <: Visitor<LValue> {
    LValueTypeChecker(private let checker: TypeChecker) {}

    public override func visit(ref: RefExpr): LValue {
        LValue(context: checker.context, name: ref.identifier.value)
    }

    public override func visit(member: MemberAccess): LValue {
        let baseType = member.baseExpr.traverse(checker)
        if (!(baseType is TClass) && !(baseType is TInterface)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR,
                "Member access on non-object type, trying to access undefined member vars.", member)
        }
        LValue(context: baseType.members, name: member.field.value)
    }
}
