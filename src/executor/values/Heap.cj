package cjcj.executor.values

import cjcj.memory_abstraction.{memory, ObjectID, Memory, MAX_ADDRESS}
import cjcj.executor.types.{TClass, TypeManager}
import cjcj.executor.utils.*
import std.collection.{ArrayList, HashMap, HashSet}

public class ObjectInstance {
    public let ty: TClass
    public let context: Context
    public var objectId: ObjectID = ObjectID()
    public var start: UInt64 = 0
    public var size: UInt64 = 0

    public init(ty: TClass, context: Context) {
        this.ty = ty
        this.context = context
    }
}

public class Runtime {
    private static let contextStack: ArrayList<Context> = ArrayList()

    public static func pushContext(ctx: Context): Unit {
        contextStack.add(ctx)
    }

    public static func popContext(): Unit {
        if (contextStack.size > 0) {
            contextStack.remove(at: contextStack.size - 1)
        }
    }

    public static func currentContext(): ?Context {
        if (contextStack.size == 0) {
            None
        } else {
            Some(contextStack[contextStack.size - 1])
        }
    }
}

class HeapRecord {
    HeapRecord(public let id: ObjectID, public let instance: ObjectInstance) {}
}

public class HeapManager {
    public static let INSTANCE: HeapManager = HeapManager()

    private let records: HashMap<ObjectID, ObjectInstance> = HashMap()

    public func resetForTests(): Unit {
        memory.deallocateExcept([])
        records.clear()
    }

    private func overlaps(start: UInt64, size: UInt64): Bool {
        let end = start + size
        for ((_, inst) in records) {
            if (start < inst.start + inst.size && end > inst.start) {
                return true
            }
        }
        false
    }

    private func findFreeStart(size: UInt64): UInt64 {
        var start: UInt64 = 0
        while (start + size <= MAX_ADDRESS) {
            if (!overlaps(start, size)) {
                return start
            }
            start += 1
        }
        throw Exception("Out of memory")
    }

    public func allocateObject(instance: ObjectInstance, size: UInt64): ObjectID {
        let start = findFreeStart(size)
        let id = memory.allocate(instance, start, size)
        instance.objectId = id
        instance.start = start
        instance.size = size
        records.add(id, instance)
        id
    }

    public func collectGarbage(): Unit {
        memory.onGCBegin()
        let marked: HashSet<ObjectID> = HashSet()
        if (let Some(ctx) <- Runtime.currentContext()) {
            markFromContext(ctx, marked)
        }
        memory.deallocateExcept(marked)
        for (id in records.keys().toArray()) {
            if (!marked.contains(id)) {
                records.remove(id)
            }
        }
        memory.onGCEnd()
    }

    private func markFromContext(ctx: Context, marked: HashSet<ObjectID>): Unit {
        for (value in ctx.collectValues()) {
            markValue(value, marked)
        }
        if (let Some(parent) <- ctx.parentContext()) {
            markFromContext(parent, marked)
        }
    }

    private func markValue(value: Value, marked: HashSet<ObjectID>): Unit {
        match (value) {
            case Value.VObject(obj) =>
                if (!marked.contains(obj.objectId)) {
                    marked.add(obj.objectId)
                    for (child in obj.context.collectValues()) {
                        markValue(child, marked)
                    }
                }
            case Value.VOption(Some(v)) => markValue(v, marked)
            case Value.VFunc(_, Some(self)) => markValue(self, marked)
            case _ => {=>}
        }
    }
}
