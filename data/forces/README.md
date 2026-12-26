# 势力兵种目录

远征军已接入爆破手和突击部队，其余目录预留。兵种数值和技能写在各自目录的 `unit.json`，由 [front_units.json](../front_units.json) 的 `unit_files` 注册。每波增援的组成和出生位置由 [front_forces.json](../front_forces.json) 配置。

| 势力 | 设定 |
| --- | --- |
| [远征军](远征军/) | 从地球前往外太空远征的人类部队 |
| [同化者](同化者/) | 擅长使用生化武器的外星腐化种族 |
| [教团](教团/) | 掌握先进科技与武器的外星文明 |

## 远征军

1. [爆破手](远征军/爆破手/unit.json)（每波 1 组，每组 4 人）
2. [防卫运输机](远征军/防卫运输机/)
3. [高射炮小队](远征军/高射炮小队/)
4. [破阵战车](远征军/破阵战车/)
5. [突击部队](远征军/突击部队/unit.json)（每波 1 组，每组 3 人）
6. [远征之星](远征军/远征之星/)
7. [阵地医疗兵](远征军/阵地医疗兵/)
8. [纵火狂徒](远征军/纵火狂徒/)

远征军突击部队采用 Dot 的[静态原稿](远征军/突击部队/source/model_source.glb)。[绑定模型与动画](../../assets/models/README.md)按 `expedition_assault` 接入，三名队员各自播放动作。

## 已选定的原创模型源文件（2026-12-26）

以下为 Hyper3D Rodin Gen-2.5 Medium 导出的独立原创静态模型，8K 三角面目标、2K PBR。每款保留未修改的 GLB 与原始发光贴图，供动画设计使用。尚未绑定骨骼、制作动画或接入战场；不改变现有兵种规则。源目录的 `.gdignore` 让原稿不被游戏自动导入，正式资产制作后再由美术设计师接入。

| 选定方案 | 模型 | 发光贴图 | 实际三角面 |
| --- | --- | --- | ---: |
| 爆破手 A | [GLB 源模型](远征军/爆破手/source/model_source.glb) | [发光贴图](远征军/爆破手/source/texture_emissive.png) | 7,576 |
| 防卫运输机 A | [GLB 源模型](远征军/防卫运输机/source/model_source.glb) | [发光贴图](远征军/防卫运输机/source/texture_emissive.png) | 7,285 |
| 破阵战车 B | [GLB 源模型](远征军/破阵战车/source/model_source.glb) | [发光贴图](远征军/破阵战车/source/texture_emissive.png) | 7,772 |
| 远征之星 B2 | [GLB 源模型](远征军/远征之星/source/model_source.glb) | [发光贴图](远征军/远征之星/source/texture_emissive.png) | 7,964 |
| 阵地医疗兵 B | [GLB 源模型](远征军/阵地医疗兵/source/model_source.glb) | [发光贴图](远征军/阵地医疗兵/source/texture_emissive.png) | 8,466 |
| 纵火狂徒 B | [GLB 源模型](远征军/纵火狂徒/source/model_source.glb) | [发光贴图](远征军/纵火狂徒/source/texture_emissive.png) | 8,925 |
