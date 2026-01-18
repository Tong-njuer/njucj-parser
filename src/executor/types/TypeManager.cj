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
    private static let typeNameCache = HashSet<String>()

    private static let nodeTypeCache = HashMap<Node, CJType>()

    private static let classTypeToDecl_ = HashMap<CJType, ClassDecl>()
    private static let interfaceTypeToDecl_ = HashMap<CJType, InterfaceDecl>()

    private static let genericParamStack = ArrayList<HashSet<String>>()

    public static func withGenericParams<R>(params: ArrayList<String>, action: () -> R): R {
        if (params.isEmpty()) {
            return action()
        }
        let set = HashSet<String>()
        for (p in params) {
            set.add(p)
        }
        genericParamStack.add(set)
        try {
            action()
        } finally {
            genericParamStack.remove(at: genericParamStack.size - 1)
        }
    }

    public static func withGenericParams<R>(param: ?GenericParam, action: () -> R): R {
        match (param) {
            case Some(p) =>
                let names = ArrayList<String>()
                for (tok in p.parameters) {
                    names.add(tok.value)
                }
                withGenericParams(names, action)
            case None => action()
        }
    }

    public static func isGenericParam(name: String): Bool {
        var i: Int64 = genericParamStack.size - 1
        while (i >= 0) {
            let set = genericParamStack[i]
            if (set.contains(name)) {
                return true
            }
            i -= 1
        }
        false
    }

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
        if (typeNameCache.contains(name)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, "Type `${name}` is already defined.", decl)
        }
        let classType = TClass(nextId(), name)
        classType.setModifiers(
            hasModifier(decl, TokenKind.OPEN) || hasModifier(decl, TokenKind.ABSTRACT),
            hasModifier(decl, TokenKind.ABSTRACT)
        )
        typeNameCache.add(name)
        nodeTypeCache.add(decl, classType)
        typeCache.add(classType.id, classType)
        classTypeToDecl_.add(classType, decl)
        classType
    }

    public static func getTInterface(decl: InterfaceDecl): TInterface {
        let name = decl.identifier.value
        if (typeNameCache.contains(name)) {
            throw CjcjRuntimeErrorWithLocation(ErrorCode.DUPLICATED_DEF, "Type `${name}` is already defined.", decl)
        }
        let interfaceType = TInterface(nextId(), name)
        typeNameCache.add(name)
        nodeTypeCache.add(decl, interfaceType)
        typeCache.add(interfaceType.id, interfaceType)
        interfaceTypeToDecl_.add(interfaceType, decl)
        interfaceType
    }

    public static func classTypeToDecl(ty: CJType): ClassDecl {
        classTypeToDecl_[ty]
    }

    public static func interfaceTypeToDecl(ty: CJType): InterfaceDecl {
        interfaceTypeToDecl_[ty]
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
        } else if (isSubtype(t1, t2)) {
            t2
        } else if (isSubtype(t2, t1)) {
            t1
        } else if (t1 == TAny || t2 == TAny) {
            TAny
        } else if (t1 == TNothing) {
            t2
        } else if (t2 == TNothing) {
            t1
        } else {
            TAny
        }
    }

    public static func isSubtype(superType: CJType, subType: CJType): Bool {
        if (superType == subType || superType == TAny || subType == TNothing) {
            return true
        }
        match ((superType, subType)) {
            case (s: TFunction, t: TFunction) =>
                if (s.paramTypes.size != t.paramTypes.size) {
                    return false
                }
                for ((sp, tp) in s.paramTypes.iterator().zip(t.paramTypes.iterator())) {
                    if (!isSubtype(tp, sp)) {
                        return false
                    }
                }
                return isSubtype(s.returnType, t.returnType)
            case (s: TClass, t: TClass) => return isClassSubtype(s, t)
            case (s: TInterface, t: TClass) => return implementsInterface(t, s)
            case (s: TInterface, t: TInterface) => return isInterfaceSubtype(s, t)
            case (s: TOption, t: TOption) => return isSubtype(s.valueType, t.valueType)
            case _ => return false
        }
    }

    public static func isErasedGenericType(ty: CJType): Bool {
        if (ty == TAny) {
            return true
        }
        match (ty) {
            case opt: TOption => opt.valueType == TAny
            case _ => false
        }
    }

    private static func isClassSubtype(superType: TClass, subType: TClass): Bool {
        if (superType == subType) {
            return true
        }
        if (superType.name == "Object") {
            return true
        }
        var current: ?TClass = Some(subType)
        while (let Some(cls) <- current) {
            if (cls == superType) {
                return true
            }
            current = cls.superClass
        }
        false
    }

    private static func implementsInterface(cls: TClass, iface: TInterface): Bool {
        for (i in cls.interfaces) {
            if (i == iface || isInterfaceSubtype(iface, i)) {
                return true
            }
        }
        if (let Some(superCls) <- cls.superClass) {
            return implementsInterface(superCls, iface)
        }
        false
    }

    private static func isInterfaceSubtype(superType: TInterface, subType: TInterface): Bool {
        if (superType == subType) {
            return true
        }
        for (sup in subType.superInterfaces) {
            if (sup == superType || isInterfaceSubtype(superType, sup)) {
                return true
            }
        }
        false
    }

    public static func getClassDeclChain(cls: TClass): ArrayList<ClassDecl> {
        let temp: ArrayList<ClassDecl> = ArrayList()
        var current: ?TClass = Some(cls)
        while (let Some(c) <- current) {
            if (let Some(decl) <- classTypeToDecl_.get(c)) {
                temp.add(decl)
            }
            current = c.superClass
        }
        let chain: ArrayList<ClassDecl> = ArrayList()
        var i: Int64 = temp.size - 1
        while (i >= 0) {
            chain.add(temp[i])
            i -= 1
        }
        chain
    }

    public static func getClassFieldCount(cls: TClass): Int64 {
        var count: Int64 = 0
        for (decl in getClassDeclChain(cls)) {
            for (member in decl.body.decls) {
                if (member is VarDecl) {
                    count += 1
                }
            }
        }
        count
    }

    public static func shouldImplicitlyCallSuperInit(cls: TClass): Bool {
        if (cls.explicitSuperInit) {
            return false
        }
        if (let Some(superCls) <- cls.superClass) {
            if (let Some(rec) <- superCls.members.getRecord("init")) {
                let fnTy = (rec.ty as TFunction).getOrThrow()
                return fnTy.paramTypes.size == 0
            }
        }
        false
    }

    public static func resetForTests(): Unit {
        nextId_ = 20
        typeCache.clear()
        typeCache.add(INVALID.id, INVALID)
        typeCache.add(TInt64.id, TInt64)
        typeCache.add(TString.id, TString)
        typeCache.add(TBool.id, TBool)
        typeCache.add(TUnit.id, TUnit)
        typeCache.add(TNothing.id, TNothing)
        typeCache.add(TAny.id, TAny)
        funcTypeCache.clear()
        optionTypeCache.clear()
        typeTypeCache.clear()
        typeNameCache.clear()
        nodeTypeCache.clear()
        classTypeToDecl_.clear()
        interfaceTypeToDecl_.clear()
    }

    private static func hasModifier(decl: Decl, kind: TokenKind): Bool {
        decl.modifiers.iterator().any({m => m.keyword.kind == kind})
    }
}

private class TypeVisitor <: Visitor<CJType> {
    static let INSTANCE = TypeVisitor()

    public override func visit(node: PrimitiveType): CJType {
        match (node.typeName.value) {
            case "Int64" => TypeManager.TInt64
            case "Bool" => TypeManager.TBool
            case "Unit" => TypeManager.TUnit
            case "Nothing" => TypeManager.TNothing
            case _ => throw Exception("Unknown primitive type: ${node.typeName.value}")
        }
    }

    public override func visit(node: RefType): CJType {
        let name = node.typeName.value
        if (TypeManager.isGenericParam(name)) {
            return TypeManager.TAny
        }
        match (name) {
            case "String" => TypeManager.TString
            case "Option" => TypeManager.getTOption(node.typeArguments[0].traverse(this))
            case "Any" => TypeManager.TAny
            case t => (TypeContext.globalContext.get(t) as TType).getOrThrow {
                throw CjcjRuntimeErrorWithLocation(ErrorCode.UNDEFINED_VAR, "Undefined type `${t}`.", node)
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
