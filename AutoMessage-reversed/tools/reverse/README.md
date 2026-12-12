# 分析脚本（可复现）

原始 dylib 放本目录下的 `AutoMessagePlugin.dylib`，然后：

```bash
python3 -m venv .venv && .venv/bin/pip install lief capstone
.venv/bin/python objc.py          # 解 objc 类/方法 -> classes.json
.venv/bin/python maps.py          # 常量表：cfstring / selrefs / classrefs / stubs
.venv/bin/python emu.py           # 线性模拟，解出每个 hook 的 class + selector
.venv/bin/python hooks_final.py   # 去重出最终 52 条 -> hooks.csv
.venv/bin/python D.py 0x11E9C     # 反汇编任意地址（带 selector/字符串/调用目标注释）
```

说明：
- `macho.py` 里 `u64()` 解的是 chained fixup 指针（`LC_DYLD_CHAINED_FIXUPS`），不是裸指针
- `objc.py` 处理的是**相对方法列表**（`entsize & 0x80000000`），name/types/imp 都是相对当前字段的 int32
- `emu.py` 是线性模拟器：handler 认 `adrp/ldr/add/mov`，`objc_getClass` 的 x0 字面量直接换成类名，
  其它 bl 按 AAPCS 清掉 x0-x18（callee-saved 的 x19+ 保留），所以能穿过 `mov x19, x0` 把类名带到 hook 点
