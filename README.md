> [!IMPORTANT]
> **本仓库已合并迁移至统一主插件仓库：[xlinNana/godot-ability-editor](https://github.com/xlinNana/godot-ability-editor)（目录：ddons/ability_editor）。**
>
> 原 projectx_fsm 与 projectx_blueprint 已合并为单个插件 **AbilityEditor**（保留全部原始 .uid 和公开 class_name，并内置统一日志、跨设备诊断报告与「旧工程一键迁移工具」）。本仓库仅作历史归档保留，不再更新。
>
> ### 快速升级步骤
> 1. 先备份/提交当前工程，移除旧插件：
>    ``bash
>    git submodule deinit -f game/addons/projectx_fsm game/addons/projectx_blueprint
>    git rm -f game/addons/projectx_fsm game/addons/projectx_blueprint
>    git submodule add -b main https://github.com/xlinNana/godot-ability-editor.git game/addons/ability_editor
>    ``
> 2. 打开 Godot，在「项目设置 → 插件」仅启用 **AbilityEditor**。
> 3. 点击菜单 **「项目 → 工具 → AbilityEditor：迁移旧版工程路径」** 预览并执行路径刷新即可。

---
# ProjectX 对象与动作蓝图运行时

对象可通过 `PXEntityPrefab` 封装为原生 `.tscn` 预制体。根节点集中绑定模型、动画、FSM、对象蓝图和黑板，内部默认使用场景内嵌的 `PXEntityProfile` 与 `PXVisualProfile`。基础入口为 `res://Assets/Prefabs/Entity.tscn`；预制体 Inspector 提供 FSM / 蓝图编辑入口，无需先创建两份外部配置文件。

预制体内嵌的对象图和黑板随拥有者场景保存，外部 `.tres` 图仍可共享与独立保存。多个场景实例各自拥有运行黑板、队列和图实例。编辑态的模型预览不会执行对象图或动作行为；玩家输入及主角选择由场景控制层负责。

一键生成的物理角色模板在 `PXCharacterBody` 下装配 `Entity / PXEntityPrefab`、碰撞体与移动能力；对象图和黑板仍由 `Entity` 持有。`move_x`、`move_y`、`move_speed` 是角色宿主写入的只读浮点反馈，蓝图不能覆盖输入方向。场景的输入路由或 AI 向角色提供移动意图，时间轴的移动策略决定实际位移；预制体中没有玩家/敌人身份开关。生成入口、模板参数和完整验收命令见 [FSM README](../projectx_fsm/README.md)。

适用于 Godot 4.7.2 工程。图定义编译为索引指令，对象图和动作图使用同一执行器；FSM 负责状态切换、动作时间轴与动画。对象配置和蓝图不区分玩家/敌人类型，输入路由与控制对象选择由使用方场景处理。

本阶段提供强类型黑板、图校验与编译、条件分支、标量计算、私有变量、事件参数、注册业务节点、对象内 FIFO 事件队列、单动作内多蓝图区间、基础图形编辑器和共享黑板面板。完整循环、内部函数与递归、逐节点调试暂停、图版本热更新、跨对象分发及 Buff/抛射物服务尚未实现。源码格式的 raw 控制流环当前会被拒绝，后续通过结构化循环节点扩展。

## 编辑入口

在 Godot 文件系统双击 PXFsmDefinition 或 PXBlueprintGraph 文件，会在同一个独立的 FSM / 蓝图编辑器原生窗口中打开文档。FSM 与蓝图共用一条标签栏，可同时打开多个文件，用标签页切换或拖动排序；重复打开相同文件会定位已有标签。工作区可与 2D / 3D / 脚本视图并排使用。通过“工具 → FSM / 蓝图编辑器”可显示统一工作区。

窗口关闭按钮只隐藏工作区，保留全部 FSM / 蓝图标签和未保存修改；标签关闭按钮、中键或 Ctrl+W 关闭单个文档，未保存时可选择保存、不保存或取消。从工具菜单重新打开后保留置顶、位置、大小与最大化状态。窗口工具栏提供“保存当前”和“保存全部”。资源创建使用文件系统“新建资源”，对象级蓝图绑定在 `PXEntityProfile.object_blueprint` 中，通用运行组件启动时自动收集运行。

工作区使用自定义标题栏，标题、置顶、最小化、最大化 / 还原和关闭按钮位于同一排。拖动标题栏空白处移动窗口，双击该区域切换最大化 / 还原；未最大化时可拖动窗口边缘或四角调整大小。

| 快捷键 | 功能 |
| --- | --- |
| Ctrl+S | 保存当前标签文档及其外部依赖 |
| Ctrl+Shift+S | 保存工作区内所有已打开文档的修改 |
| Ctrl+Z / Ctrl+Y 或 Ctrl+Shift+Z | 撤销 / 重做；文本框中优先编辑文本 |
| Ctrl+W | 关闭当前标签 |
| Ctrl+Tab / Ctrl+Shift+Tab | 切换到下一个 / 上一个标签 |
| Ctrl+Shift+K | 校验当前蓝图 |

动作蓝图另有时间轴快捷入口。在 FSM 标签双击状态打开该 FSM 独立的 Timeline 窗口，从“新增”菜单创建蓝图轨道，再在轨道内右键新建蓝图区间，选择新建或引用已有图。双击紫色区间会在统一标签栏打开对应蓝图，Timeline 保持打开，可与当前 FSM 或蓝图标签并排编辑。不同 FSM 各自保留自己的 Timeline；切换标签不改变播放头和区间选择。蓝图顶部“定位所属 FSM”可切换到关联的 FSM 标签。区间名称来自图的 display_name，普通区间仍可双击改名。

FSM 与蓝图标签共用工作区右侧的黑板面板，编辑同一份共享 schema；原右侧独立配置面板与蓝图底部配置条已移除，改为按需在画布左上角弹出配置抽屉（避让画布左上角工具栏，支持拖动调整宽度）。选中蓝图节点或新建节点时，左上角抽屉自动展示该节点的类型化配置表单与删除操作；右键画布“图变量与事件配置”、顶部“配置属性”或黑板“配置”时，同一抽屉切换展示对应的属性检查器。点击画布空白、点击抽屉关闭按钮、按 Esc（未在文本框输入时）、删除所选节点或多选多个节点时自动收起抽屉。Timeline 将空间留给轨道和动画预览，并同样采用左上角抽屉配置轨道、区间、帧事件与动作属性。原转换列表位于“转换管理”弹窗。黑板默认显示字段和初始值，展开“运行监看”可选择具体实例并显示当前值。运行值通过调试会话只读同步，结束运行后清空。编辑初始值会更新资源，并在下一次会话生效。物理反馈不能被改成可写。

右键蓝图空白处直接选择节点类型，右键节点或按 Delete 删除；enter/exit 均可删除，没有入口的图合法且不执行逻辑。节点按事件（红）、控制（琥珀）、数据（青蓝）、业务（紫）分类在左侧色条与标题图标上着色（每类一个图标）；执行引脚使用白色箭头形，数据引脚按具体类型着色（`bool` 红、`int` 青绿、`float` 绿、`String` 粉、`Vector2/3` 金黄，未连线为空心、已连线为实心），连线继承源引脚颜色并带深色描边底；拖拽连线时高亮兼容目标引脚并淡化无兼容引脚的节点；运行调试态使用绿色执行流光点与传值等宽胶囊提示。画布支持移动、连线、配置、重命名与撤销。FSM 中引用的外部图和独立文件入口复用同一编辑副本，保存保留外部图及 schema 引用。更换文档会切换黑板上下文，未绑定时不会沿用上一个角色的 schema。

共享黑板唯一绑定在 `PXEntityProfile.blackboard_schema`。FSM 与蓝图都不再保存 schema 或反向对象配置；独立图通过编辑器选择对象上下文，在该对象的黑板定义下校验。未选择上下文的图仍可使用私有变量；创建或编辑共享黑板时必须选择对象配置。多个对象可以引用同一个 FSM 或图，各自使用独立配置和运行实例。

共享黑板内嵌在对象配置中时，需要保存该对象配置才能落盘；外部黑板资源作为共享依赖保存。工作区内相关视图使用同一份草稿，编辑初值、撤销、保存和脏标记均追踪实际的资源归属。

蓝图区间沿用普通区间的移动、缩放、删除、轨道删除与帧率同步机制，支持保存重载。行为轨道只容纳普通内容，蓝图轨道只容纳蓝图区间；非空轨道类型不匹配会阻止保存。选择同一图资源再次添加区间时复用当前文档中的编辑副本。

如果工具菜单没有对应入口，请在“项目 → 项目设置 → 插件”中确认 ProjectX Blueprint 与 ProjectX FSM 均启用；无需修改主场景。

## 文件与接入

| 文件 | 职责 |
| --- | --- |
| graph_definition.gd | 图 ID、格式版本、变量、事件声明与节点数组 |
| blackboard_schema.gd 和 blackboard.gd | 字段类型、默认值、写权限及 FSM 参数投影 |
| registry.gd | 程序注册的业务节点输入签名、可选入参默认值、内置动作定义与 Callable |
| compiler.gd | 端口和类型检查、索引解析、拓扑检查及各指令的数据求值计划 |
| instance.gd | 实例变量、入口执行、指令预算和业务调用 |
| host.gd | 对象和动作实例、会话代次、事件分发、生命周期及错误上报 |
| debug/runtime_monitor.gd、debug/editor_bridge.gd 与 debug/entity_monitor_window.gd | 运行实例只读快照、调试会话同步、蓝图执行流/传值追踪与独立实体运行监控窗口 |

对象配置 `PXEntityProfile` 集中引用 FSM、对象蓝图、共享黑板和可选的 `PXVisualProfile`。表现配置包含模型场景、动画库与动画源，State 动作页通过它选择动画并预览；动画需要与目标骨架和轨道路径兼容。没有表现配置的对象可只运行逻辑。

运行快照使用 EngineDebugger / EditorDebuggerPlugin，仅在有活动调试器的 debug 构建中发送（默认每 0.05 秒一次，上限 64 个角色、每角色 256 字段），支持共享黑板值、蓝图私有变量、蓝图当前执行节点与跟随流连线高亮、数据连线实时传值显示，以及独立的「实体运行监控」窗口（属性、Tag、系统状态、Buff 与 FSM 历史）；非调试构建零追踪开销。节点断点、单步暂停与热更新仍未实现。

`PXEntityController` 从对象配置读取唯一的黑板和对象图，自动收集 FSM 全部动作区间图并编译；同标识但不同内容的图会报错。配置资源只保存定义，Runner、Context、黑板、图实例和事件队列由每个对象独立持有。使用 `register_action(id, inputs, handler, optional_defaults = {})` 注册受控业务处理器，`register_feedback` 声明专用组件的只读反馈契约；`bind_capability` 或场景内 `capability_paths` 将能力注入当前对象。当存在可用的 `PXSkeletonAnimationAdapter` 且尚未覆盖注册时，`PXEntityController` 会自动注册内置的 `&"play_animation"` 业务动作。移动、战斗与交互组件提供实际业务能力，配置选择已有能力组合。

场景中可直接添加 Controller 节点并设置 `entity_profile`，默认自动启动和更新行为运行层；模型、碰撞体、移动、战斗与输入组件由使用方提供。手动装配时关闭 `autostart`，在初始化前注册业务节点、反馈字段并绑定能力，再调用 `initialize` 和 `start(feedback)`。关闭 `automatic_physics` 后每物理轮调用一次 `step(delta, feedback, events)`；手动调用 `frame(delta)` 时关闭 `automatic_frame`。`send_event` 投递 FSM 事件，`send_blueprint_event` 投递对象内蓝图业务事件。停止与释放节点会清理动作及对象图实例。

`Host.configure(runner, schema, graphs_by_id, registry)` 预编译全部图，并检查同名事件签名一致。启动角色会话用 `Host.start(role_graph_id, context)`，随后启动 FSM。每轮在更新物理反馈后调用 `Host.update(delta)`，再 `runner.advance(delta)`，最后 `Host.flush()`。每帧入口使用 `Host.update(delta, false)`，不额外推进 FSM。

Runner 新增 `action_activated(action_id, graph_id, execution_id)`、`action_deactivated(action_id, execution_id, reason)` 和 `stopped(reason)`。激活通知位于分配 execution_id 后、零帧前；非循环完成时退出一次，之后状态离开不重复退出；取消时在区间清理后、旧 execution_id 清空前退出。旧整体动作图循环跨周不退出。新的蓝图区间在每轮循环重新进入，分配独立实例；区间采用左闭右开范围，跨过整个区间也执行进入和退出，动作停止时清理所有活跃实例。停止角色会话先退出动作图，再退出角色图。

## v1 图格式

`format_version = 1`；`graph_id` 使用稳定 StringName。`variables` 和黑板 schema 的 `fields` 为以下声明表：

```gdscript
{"counter": {"type": TYPE_INT, "default": 0, "writable": true}}
```

支持 bool、int、float、String、Vector2、Vector3；浮点和向量必须有限。类型严格匹配，不隐式转换 int/float，也不把 StringName 当作 String 值。字段名和节点 ID 支持 String/StringName。首阶段不开放数组、字典和对象作为值，因此事件参数保持值语义，不泄露可变业务对象。

schema 的只读字段由宿主调用 `write(key, value, true)` 或 `import_feedback(context.parameters)` 更新。蓝图写入经过权限检查。向 FSM publish 的是值投影，不是黑板内部 Dictionary；宿主只从投影导入声明为只读的反馈字段，防止旧投影覆盖蓝图业务结果。

通过 `PXEntityController.register_feedback(key, value_type)` 声明的反馈字段，在 schema 中存在时必须保持注册类型并设为只读；不能通过修改 schema 授予蓝图写权限。

节点为 Dictionary，包含 `id`、`type`、可选 `config`、`inputs`、`next`。`inputs` 将端口名映射到只读节点 ID；`next` 将执行输出端口映射到单个操作节点 ID。缺少执行连接表示本路径结束，禁止隐式扇出和连回事件入口。

```gdscript
{"id": "tick", "type": "entry", "config": {"event": "physics"}, "next": {"out": "set"}}
{"id": "one", "type": "constant", "config": {"value": 1}}
{"id": "set", "type": "write", "config": {"key": "counter"}, "inputs": {"value": "one"}}
```

| 节点 type | config | 输入 | 执行输出 |
| --- | --- | --- | --- |
| entry | event | 无 | out |
| constant | value | 无 | 无 |
| read 和 variable | key | 无 | 无 |
| argument | key、value_type | 无 | 无 |
| add | value_type 为 int/float | a、b | 无 |
| less 和 equal | value_type | a、b | 无 |
| write 和 set_variable | key | value | out |
| branch | 无 | condition 为 bool | true、false |
| call | action 为注册节点 ID | 注册签名中的必填与可选端口（可选端口未连线时使用默认值） | success、failure |
| emit | event 为已声明业务事件 | 事件签名中的各端口 | out |

### 可选入参默认值与内置 `play_animation` 动作

`PXBlueprintRegistry.register_action(id, inputs, handler, optional_defaults = {})` 支持为 `"call"` 动作声明可选入参默认值（每个默认值键必须存在于 `inputs` 且类型严格匹配）。编译期允许省略已在 `optional_defaults` 中声明的端口（必填端口仍强制连线，未声明端口报错）；运行期 `PXBlueprintInstance` 先以默认值初始化参数字典，再用已连线端口的求值结果覆盖后调用 `handler`。编辑器内置动作清单统一由 `PXBlueprintRegistry.register_builtin_editor_actions(registry)` 注册，图形编辑器会为可选端口标注 `(可选)` 并提示默认值。

系统内置 `play_animation` 动作（由 `PXEntityController` 绑定至 `PXSkeletonAnimationAdapter.play_animation`），用于让蓝图直接播放角色动画并默认复用集中式动画融合表：

- **必填入参**：
  - `animation_name: String`：目标动画名（对应角色 `AnimationPlayer` 动画库中的键）。
- **可选入参**（不连线即采用默认值）：
  - `looping: bool = false`：是否循环播放。
  - `speed: float = 1.0`：播放倍速。
  - `blend_seconds: float = -1.0`：显式覆盖融合时长；`< 0.0` 表示不覆盖，自动走集中式 `PXAnimationBlendConfig` 融合表解析。
  - `blend_curve: int = -1`：显式覆盖融合曲线（`0=LINEAR`、`1=SMOOTH`、`2=EASE_IN`、`3=EASE_OUT`）；`< 0` 表示不覆盖，自动走融合表解析。
- **与 FSM 的播放权交接**：调用 `play_animation` 进入直播播放期间，`PXFsmRunner` 暂不以当前 FSM 状态覆写骨架采样；若中途满足 FSM 跳转条件则自动按融合表平滑切换至新状态；非循环动画播完瞬间会立即评估 FSM 跳转条件（含动作完成条件），命中则平滑融合进入下一状态，无匹配时停留在末帧保持，直至下次 FSM 切换或再次调用 `play_animation`。

less 只比较 int/float；equal 要求两侧类型一致。每个执行节点开始一个新的只读求值周期，同一周期内共享数据依赖只求值一次；下一个执行节点重新读取黑板和私有变量。业务节点只按执行线调用，没有可供数据线读取的副作用输出；后续增加输出时再补控制流支配校验。

保留入口为 `enter()`、`exit(reason: String)`、`physics(delta: float)` 和 `frame(delta: float)`。自定义事件通过 `graph.events = {"hit": {"amount": TYPE_INT}}` 声明；同一图每个事件最多一个入口。argument 必须在所有可达入口的签名中类型一致，未声明的参数读取不能通过编译。

## 队列、身份和故障协议

`Host.send_event(name, payload)` 只排队，不递归执行。多个区间图按轨道序号和区间 ID 接收更新与事件。`flush()` 对每个事件冻结接收实例列表，依次执行角色图和动作图，再处理队尾派生事件。emit 在执行到该节点时入队；业务处理器也可以通过宿主提供的专用能力排队。宿主执行图入口时禁止重入 update 或 flush。

动作定向投递使用 `send_event(name, payload, execution_id, expected_session)`，必须同时提供会话代次；通过 `active_actions()` 获取身份副本。会话重启递增 session，每次动作激活分配 execution_id。投递前重新校验，完成、取消或重生后的旧定向通知不转投新动作。未知事件、参数类型不符、保留事件及过期目标返回 false。

区间定向通知在上述参数后增加 target_activation；从 active_actions() 获取 activation 和 item_id。每次区间激活独立编号，不修改动作的 execution_id；旧区间的排队通知不会转投循环或重入后的新实例。action_variables(activation) 返回该实例的私有变量副本。

图内指令预算默认 10000；角色队列容量和一次 flush 的事件预算默认 256，均可配置。编译错误阻止启动；解释错误、业务处理器失效和队列预算超限使当前角色 Context.fail，宿主在安全边界停止该角色的 FSM 并执行退出清理。其他角色继续运行。已执行的副作用不回滚；退出入口有独立的一次有界执行机会。注册处理器返回 false 是预期业务失败，走 failure 端口，不停止角色；返回非 bool 属于协议错误。

首阶段不提供蓝图等待、任意 Godot 方法调用、直接切换 FSM 的节点或自动向 FSM 事件队列转发业务通知。角色会话重启时黑板恢复 schema 默认值并重新导入物理反馈，角色图与动作图私有变量重置。后续如需跨重生保留业务变量，应明确提出产品策略后增加。

当前实现对编译产物作实例快照以隔离外部修改；共享不可变程序、紧凑数值操作码与更多槽位优化留待基准验证后引入，不以当前代码承诺 50 角色的性能上限。
