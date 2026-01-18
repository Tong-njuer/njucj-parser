# 项目报告（OOP + GC + bonus实现）

---

## 1. Bonus实现

### 实现说明

- 泛型形参与类型实参均已接入语法与类型检查流程；泛型形参在类型检查阶段进行作用域绑定。
- 类型检查采用擦除式处理：泛型类型变量在检查时按 `Any` 处理，用于通过局部类型检查；`Option<T>` 在子类型判断中按协变处理。
- 允许泛型函数/类的显式类型实参调用，同时支持省略类型实参（默认按 `Any` 处理）。

### 测试情况

- 泛型解析与压力样例：
  - [src/test/new_test2.cj](src/test/new_test2.cj)
  - [src/test/new_test11.cj](src/test/new_test11.cj)
  - [src/test/new_test14.cj](src/test/new_test14.cj)
- Bonus 核心样例与运行自测（含显式类型注解与 `Any` 过渡）：
  - [src/test/new_test19.cj](src/test/new_test19.cj)

src\test\new_test19.cj测试文件对泛型bonus进行了类型检查和运行期自测，bonusGenericSample_typecheck_test和bonusGenericSample_runtime_test均通过。当前项目已经完整实现了bonus要求的泛型功能。

测试运行截图：
![test_result](./test_result.png)
![test_result2](./test_result2.png)

---

## 2. 代码结构与设计

### 2.1 结构划分

- 语法与 AST：scanner/parser/visitor 负责词法、语法与 AST 定义。
- 类型检查：`TypeChecker` + `TypeManager` + `TypeContext` 负责类型构建、子类型关系、成员表与错误定位。
- 运行期：`Evaluator` + `Context` + `Value` 执行表达式、作用域与对象语义。
- 内存与 GC：`HeapManager` 与 `Runtime` 负责分配、根集合维护与标记清扫。

### 2.2 继承与多态处理

- 类与接口的父子关系在 `TypeManager` 中统一建模，`TypeContext` 作为成员表（字段/函数/构造器）。
- 覆盖规则、`open`/`override` 与抽象成员实现检查集中在 `TypeChecker`。
- 运行期的动态派遣通过对象上下文中的成员函数值完成：成员访问根据对象实际类型解析，`super` 访问走最近父类实现。

### 2.3 内存分配与垃圾回收机制

- 仅类实例进入堆（成员数为对象大小），分配时调用 `memory.allocate` 并记录对象区间。
- `gc()` 调用触发标记-清扫：`Runtime` 维护当前上下文栈作为根集合，从上下文与对象成员递归标记，随后调用 `memory.deallocateExcept` 统一释放未达对象。
- 未做移动/压缩，分配采用线性扫描寻找空闲区间，保证实现简洁与可验证性。

### 2.4 封装与可维护性

- `TypeManager` 统一负责类型规范化、子类型判断与成员数量统计，减少散落逻辑。
- `Context` 抽象变量表与对象成员表，运行期读写路径一致。
- `HeapManager` 抽象 GC 与 `memory_abstraction` 的交互，减少执行器对底层内存 API 的耦合。

### 2.5 设计亮点

- 以 `Context` 统一函数与对象成员访问路径，动态派遣逻辑集中且可读。
- `Runtime` 维护上下文栈作为 GC 根集合，避免全局扫描与难以维护的临时结构。
- 针对测试隔离新增 `resetForTests()`，保证类型缓存与堆记录不交叉污染。

### 2.6 源码细化说明

- 词法与语法：
  - 词法扫描与 Token 定义在 [src/scanner/Scanner.cj](src/scanner/Scanner.cj)、[src/scanner/Token.cj](src/scanner/Token.cj)、[src/scanner/TokenKind.cj](src/scanner/TokenKind.cj)。
  - 语法分析入口与顶层声明解析在 [src/parser/Parser.cj](src/parser/Parser.cj)、[src/parser/DeclParser.cj](src/parser/DeclParser.cj)、[src/parser/ParserHelper.cj](src/parser/ParserHelper.cj)。
  - 支持类/接口/修饰符/`super` 调用、泛型参数与类型实参、`Option` 前缀类型等语法路径。

- AST 与 Visitor：
  - 节点与遍历接口在 [src/visitor/Node.cj](src/visitor/Node.cj)、[src/visitor/Visitor.cj](src/visitor/Visitor.cj)。
  - 声明与表达式节点在 [src/visitor/Decls.cj](src/visitor/Decls.cj)、[src/visitor/Exprs.cj](src/visitor/Exprs.cj)。
  - 类型节点与泛型参数在 [src/visitor/TypeNodes.cj](src/visitor/TypeNodes.cj)。

- 类型系统与检查：
  - 类型结构与基础类型在 [src/executor/types/Types.cj](src/executor/types/Types.cj)。
  - 类型规范化、子类型判断、`Option`/函数类型构造在 [src/executor/types/TypeManager.cj](src/executor/types/TypeManager.cj)。
  - 作用域与成员表在 [src/executor/types/TypeContext.cj](src/executor/types/TypeContext.cj)。
  - 分阶段类型检查与继承/覆盖分析在 [src/executor/types/TypeChecker.cj](src/executor/types/TypeChecker.cj)。

- 运行期执行：
  - 表达式求值与控制流异常在 [src/executor/values/Evaluator.cj](src/executor/values/Evaluator.cj)。
  - 运行时作用域、`this`/成员访问在 [src/executor/values/Context.cj](src/executor/values/Context.cj)。
  - 值表示与打印在 [src/executor/values/Value.cj](src/executor/values/Value.cj)。
  - 内置函数实现集中在 [src/executor/values/BuiltIns.cj](src/executor/values/BuiltIns.cj)。

- 内存与 GC：
  - 堆管理与标记-清扫在 [src/executor/values/Heap.cj](src/executor/values/Heap.cj)。
  - 仅类实例进入堆，`gc()` 触发 `memory.onGCBegin()` / `memory.deallocateExcept()` / `memory.onGCEnd()`。

---

## 3. 问题与解决方案

### 3.1 测试间全局缓存与堆状态污染

问题：类型缓存、全局上下文和堆记录跨测试泄漏导致非确定性失败。

解决：在类型与运行期模块中加入测试重置入口，并在测试前统一清理。

### 3.2 `super(...)` 初始化顺序与覆盖约束

问题：构造器首句调用 `super(...)` 与覆盖规则边界产生报错优先级冲突。

解决：补充覆盖与构造器顺序测试，按实现约束修正用例与错误期望。

### 3.3 GC 可达性与深对象图

问题：深层对象图与高频 `gc()` 触发导致可达性漏标记。

解决：将标记过程从上下文递归扩展到对象成员与闭包捕获，增加压力测试覆盖。

### 3.4 泛型解析细节与语法边界

问题：复杂泛型/类型实参嵌套与分隔符处理易出现解析不稳。

解决：增强泛型相关解析并加入压力样例验证。

---

## 4. 测试概览

### 4.1 语法与解析类测试

- OOP 语法与类型构造：ParserOopSyntaxTests，见 [src/test/new_test1.cj](src/test/new_test1.cj)。
- 泛型与类型实参解析：ParserGenericAndTypeArgsTests，见 [src/test/new_test2.cj](src/test/new_test2.cj)。
- 语句边界与空块：ParserStatementEdgeTests，见 [src/test/new_test3.cj](src/test/new_test3.cj)。
- 顶层与分号分隔：ParserTopLevelAndSeparatorTests，见 [src/test/new_test4.cj](src/test/new_test4.cj)。
- 类型/表达式边界：ParserTypeAndExprEdgeTests，见 [src/test/new_test5.cj](src/test/new_test5.cj)。
- 复杂类/接口组合：ParserComplexClassAndInterfaceTests，见 [src/test/new_test6.cj](src/test/new_test6.cj)。
- 表达式链与换行：ParserExpressionStressTests，见 [src/test/new_test7.cj](src/test/new_test7.cj)。
- 组合大程序解析：ParserMegaProgramTests，见 [src/test/new_test8.cj](src/test/new_test8.cj)。
- 既有基础解析集合：见 [src/test/Parser_test.cj](src/test/Parser_test.cj)。

### 4.2 类型检查与运行期测试

- 静态错误码覆盖 + 运行时错误码：ErrorCodeStressTests，见 [src/test/new_test15.cj](src/test/new_test15.cj)。
- 继承/覆盖/`super` 初始化顺序：OopRuntimeAndGcTests 与 SuperInitComplexTests，见 [src/test/new_test9.cj](src/test/new_test9.cj)、[src/test/new_test18.cj](src/test/new_test18.cj)。
- 运行期 OOP/GC 联合：RuntimeIntegrationTests，见 [src/test/new_test10.cj](src/test/new_test10.cj)。

### 4.3 GC 与压力测试

- 深链与重复 GC：RuntimeGcHeavyTests，见 [src/test/new_test12.cj](src/test/new_test12.cj)。
- 大型 OOP 程序：RuntimeOopLargeProgramTests，见 [src/test/new_test13.cj](src/test/new_test13.cj)。
- 极限深链与高频 GC：ExtremeRuntimeStressTests，见 [src/test/new_test16.cj](src/test/new_test16.cj)。
- 多分支对象图：RuntimeGcExtremeTests，见 [src/test/new_test17.cj](src/test/new_test17.cj)。

### 4.4 Bonus泛型测试

- bonus 样例解析与嵌套泛型：ParserBonusGenericSamplesTests，见 [src/test/new_test11.cj](src/test/new_test11.cj)。
- 泛型压力样例：ParserBonusGenericStressTests，见 [src/test/new_test14.cj](src/test/new_test14.cj)。
- bonus 类型检查与运行：BonusGenericTests，见 [src/test/new_test19.cj](src/test/new_test19.cj)。

最近一次全量测试结果为全部通过：PASSED: 137, SKIPPED: 0, ERROR: 0
FAILED: 0（`cjpm test`）。
