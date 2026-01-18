package cjcj.executor.values

import cjcj.executor.utils.*
import cjcj.visitor.*

class LValue {
    LValue(public let context!: Context, public let name!: String) {}
}

class LValueEvaluator <: Visitor<LValue> {
    LValueEvaluator(private let evaluator: Evaluator) {}

    public override func visit(ref: RefExpr): LValue {
        LValue(context: evaluator.context, name: ref.identifier.value)
    }

    public override func visit(member: MemberAccess): LValue {
        let baseVal = member.baseExpr.traverse(evaluator)
        match (baseVal) {
            case VObject(obj) => LValue(context: obj.context, name: member.field.value)
            case _ => unreachable()
        }
    }
}
