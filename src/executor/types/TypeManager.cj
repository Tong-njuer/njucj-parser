package cjcj.executor.types

import cjcj.executor.utils.*
import cjcj.scanner.TokenKind
import cjcj.visitor.*
import std.collection.{ArrayList, HashMap, HashSet, collectArray}
import std.reflect.ClassTypeInfo

public class TypeManager {
    public static let INVALID: CJType = TBasic(BasicTypeKind.TInvalid)
    public static let TInt64: CJType = TBasic(BasicTypeKind.TInt64)
    public static let TString: CJType = TBasic(BasicTypeKind.TString)
    public static let TBool: CJType = TBasic(BasicTypeKind.TBool)
    public static let TUnit: CJType = TBasic(BasicTypeKind.TUnit)
    public static let TNothing: CJType = TBasic(BasicTypeKind.TNothing)
    public static let TAny: CJType = TBasic(BasicTypeKind.TAny)

    private static var nextId_: Int64 = 20 // Reserve small ids for basic types

    private static func nextId(): TypeId {
        let id = nextId_
        nextId_ += 1
        TypeId(id)
    }

    private static let typeCache = HashMap<TypeId, CJType>(
        [INVALID, TInt64, TString, TBool, TUnit, TNothing, TAny].iterator().map {ty: CJType => (ty.id, ty)} |>
            collectArray)

    private static let funcTypeCache = HashMap<FunctionTypeDesc, TFunction>()
    private static let optionTypeCache = HashMap<CJType, TOption>()
    private static let typeTypeCache = HashMap<CJType, TType>()
    private static let classTypeCache = HashSet<String>()

    private static let nodeTypeCache = HashMap<Node, CJType>()

    private static let classTypeToDecl_ = HashMap<CJType, ClassDecl>()

    public static func getTFunction(paramTypes: Collection<CJType>, returnType: CJType): TFunction {
        let desc = FunctionTypeDesc(paramTypes, returnType)
        if (let Some(ty) <- funcTypeCache.get(desc)) {
            ty
        } else {
            let funcType = TFunction(nextId(), desc.paramTypes, desc.returnType)
            funcTypeCache.add(desc, funcType)
            typeCache.add(funcType.id, funcType)
            funcType
        }
    }

    public static func getTOption(valueType: CJType): TOption {
        if (let Some(ty) <- optionTypeCache.get(valueType)) {
            ty
        } else {
            let optionType = TOption(nextId(), valueType)
            optionTypeCache.add(valueType, optionType)
            typeCache.add(optionType.id, optionType)
            optionType.members.declare(
                id: "isSome",
                ty: getTFunction([], TBool),
                builtIn: BuiltInValue.FnIsSome,
                kind: DefKind.Func
            )
            optionType.members.declare(
                id: "isNone",
                ty: getTFunction([], TBool),
                builtIn: BuiltInValue.FnIsNone,
                kind: DefKind.Func
            )
            optionType.members.declare(
                id: "getOrThrow",
                ty: getTFunction([], valueType),
                builtIn: BuiltInValue.FnGetOrThrow,
                kind: DefKind.Func
            )
            optionType
        }
    }

    public static func getTType(ty: CJType): TType {
        if (let Some(tType) <- typeTypeCache.get(ty)) {
            tType
        } else if (ty is TType) {
            throw Exception("Cannot create Type<Type>")
        } else {
            let typeType = TType(nextId(), ty)
            typeTypeCache.add(ty, typeType)
            typeCache.add(typeType.id, typeType)
            if (let tOption: TOption <- ty) {
                typeType.members.declare(
                    id: "Some",
                    ty: getTFunction([tOption.valueType], tOption),
                    builtIn: BuiltInValue.FnSome,
                    kind: DefKind.Func
                )
                typeType.members.declare(
                    id: "None",
                    ty: tOption,
                    builtIn: BuiltInValue.ValNone,
                    kind: DefKind.Let
                )
            }
            typeType
        }
    }

    public static func getTClass(decl: ClassDecl): TClass {
        let name = decl.identifier.value
        if (classTypeCache.contains(name)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, "Class `${name}` is already defined.", decl)
        }
        let classType = TClass(nextId(), name)
        classTypeCache.add(name)
        nodeTypeCache.add(decl, classType)
        typeCache.add(classType.id, classType)
        classTypeToDecl_.add(classType, decl)
        classType
    }

    public static func classTypeToDecl(ty: CJType): ClassDecl {
        classTypeToDecl_[ty]
    }

    public static func typeNodeToType(node: TypeNode): CJType {
        if (let Some(ty) <- nodeTypeCache.get(node)) {
            return ty
        }
        withLocation(node) {
            let ty = node.traverse(TypeVisitor.INSTANCE)
            nodeTypeCache.add(node, ty)
            ty
        }
    }

    public static func funcDeclToType(node: FuncDecl): TFunction {
        if (let Some(ty) <- nodeTypeCache.get(node)) {
            return (ty as TFunction).getOrThrow()
        }
        let paramTypes = ArrayList<CJType>()
        for (param in node.params) {
            paramTypes.add(typeNodeToType(param.paramType))
        }
        if (node.keyword.kind == TokenKind.INIT) {
            let ty = getTFunction(paramTypes, TUnit)
            nodeTypeCache.add(node, ty)
            ty
        } else if (let Some(returnType) <- node.declType) {
            let ty = TypeManager.getTFunction(paramTypes, typeNodeToType(returnType))
            nodeTypeCache.add(node, ty)
            ty
        } else {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.FUNC_MISSING_RETURN_TYPE,
                "Function `${node.identifier.value}` is missing return type.", node)
        }
    }

    public static func recordType(node: Node, ty: CJType): CJType {
        if (ty is TType && !(node is RefExpr)) {
            throw Exception("${ClassTypeInfo.of(node)} should not have TType")
        }
        nodeTypeCache.add(node, ty)
        ty
    }

    public static func recordType(node: Node, getType: () -> CJType): CJType {
        recordType(node, getType())
    }

    public static func getType(node: Node): CJType {
        if (let Some(ty) <- nodeTypeCache.get(node)) {
            ty
        } else if (let typeNode: TypeNode <- node) {
            typeNodeToType(typeNode)
        } else if (!(node is Expr) || node is AssignExpr || node is WhileExpr) {
            TUnit
        } else if (node is JumpExpr || node is ReturnExpr) {
            TNothing
        } else {
            throw Exception("Type for ${ClassTypeInfo.of(node)} at ${getPosition(node).toString()} is not recorded")
        }
    }

    public static func getType(id: TypeId): CJType {
        typeCache[id]
    }

    public static func coerceTypes(t1: CJType, t2: CJType): CJType {
        if (t1 == INVALID || t2 == INVALID) {
            INVALID
        } else if (t1 == t2) {
            t1
        } else if (t1 == TAny || t2 == TAny) {
            TAny
        } else if (t1 == TNothing) {
            t2
        } else if (t2 == TNothing) {
            t1
        } else {
            INVALID
        }
    }

    public static func isSubtype(superType: CJType, subType: CJType) {
        superType == subType || superType == TAny || subType == TNothing
    }
}

private class TypeVisitor <: Visitor<CJType> {
    static let INSTANCE = TypeVisitor()

    public override func visit(node: PrimitiveType): CJType {
        match (node.typeName.value) {
            case "Int64" => TypeManager.TInt64
            case "Bool" => TypeManager.TBool
            case "Unit" => TypeManager.TUnit
            case _ => throw Exception("Unknown primitive type: ${node.typeName.value}")
        }
    }

    public override func visit(node: RefType): CJType {
        match (node.typeName.value) {
            case "String" => TypeManager.TString
            case "Option" => TypeManager.getTOption(node.typeArguments[0].traverse(this))
            case t => (TypeContext.globalContext.get(t) as TType).getOrThrow {
                CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Undefined type `${t}`.", node)
            }.ty
        }
    }

    public override func visit(node: FuncType): CJType {
        let paramTypes = ArrayList<CJType>()
        for (paramType in node.paramTypes) {
            paramTypes.add(paramType.traverse(this))
        }
        let returnType = node.returnType.traverse(this)
        TypeManager.getTFunction(paramTypes, returnType)
    }
}

private struct FunctionTypeDesc <: Equatable<FunctionTypeDesc> & Hashable {
    private FunctionTypeDesc(let paramTypes: Array<CJType>, let returnType: CJType, private let hashCode_: Int64) {}

    init(paramTypes: Collection<CJType>, returnType: CJType) {
        this(paramTypes.toArray(), returnType, FunctionTypeDesc.calcHashCode(paramTypes, returnType))
    }

    public operator func ==(other: FunctionTypeDesc): Bool {
        paramTypes == other.paramTypes && returnType == other.returnType
    }

    public func hashCode(): Int64 {
        hashCode_
    }

    @OverflowWrapping
    private static func calcHashCode(paramTypes: Collection<CJType>, returnType: CJType): Int64 {
        var hash: Int64 = paramTypes.size
        for (ty in paramTypes) {
            hash = hash * 31 + ty.hashCode()
        }
        hash = hash * 31 + returnType.hashCode()
        hash
    }
}
