# 三合一开关机首页版 · 前后减速

本版从 `SSVEP_ThreeInOne_PowerFirst_20261115` 派生，只调整第 3 页前进、后退对应的 Y 轴 DAC 码。按原接线文档的 2.000 V 标称参考值换算，前进用 `0xA00`（2.50 V），后退用 `0x2CD`（约 0.70 V）。两档的 X 轴均为中位 `0x666`（约 1.60 V）。待机两轴同为 `0x666`。实际输出电压和轮速待实测。 [TLV5618A 数据手册](https://www.ti.com/lit/ds/symlink/tlv5618a.pdf)

基于 `SSVEP_ThreeInOne_PanelFix_SmallShift_20261112`。FPGA 上电或复位后，HDMI 从功能控制页开始。S3 和注视翻页均按下表循环。

| 页码 | 界面 | 注视翻页 |
|---|---|---|
| 1 / 3 | 功能控制（开关机、喇叭、静音） | 15 Hz → 第 2 页 |
| 2 / 3 | 速度与求助（速度加、速度减、SOS） | 15 Hz → 第 3 页 |
| 3 / 3 | 方向控制（前进、后退、左转、右转） | 中央 17 Hz → 第 1 页 |

当前线束按下表使用。脑控、拨码和 S2 的请求先按功能合并，再重排到物理输出。

| 功能 | 物理针 | FPGA 球位 |
|---|---|---|
| 开关机 | P7-8 | F14 |
| 喇叭 | P7-9 | E13 |
| 速度加 | P7-13 | C13 |
| 速度减 | P7-14 | B13 |
| SOS | P7-10 | E14 |
| 静音 | P7-15 | D14 |

顶部状态指示改为 SOS 读 P7-17/C14，静音读 P7-16/D15。这两路是反馈输入。

脑控从第 1 页翻到第 2 页后，需要移开视线再注视 15 Hz，才能脑控翻到第 3 页。405 个新接受的连续样本覆盖 312 点计算跨度和最多 93 点的结果滞后。随后需有两个连续窗口达标。每个窗口至少有两路有效通道，15 Hz 分数低于 0.32（Q28），且 15 Hz 未成为有效候选。阈值来自现有回放数据，实板待测。坏帧、断流和无效窗口无法解除锁定。解锁时清零确认，接下来需要连续三次确认才能翻到第 3 页。S3 可直接翻页，S2 独立触发开关机。

17 Hz 识别参数、注意力评分规则、情绪、串口恢复和动作保持时间沿用基线。为降低布线压力，注意力评分除法改用逐拍右移，SSVEP 宽位移拆成固定步进。后者会增加部分计算周期。41 个注意力窗口与基线显示和握手逐拍一致，809 组除法算术用例及 18 个 SSVEP 评分窗口通过逐值对照。

工程入口为 `project/fusion.gprj`。新版位流为 `delivery/three_in_one_power_first_slow_fb.fs`。12 项 RTL 回归通过，包含 DAC 串行输出及动作结束回中检查。交付位流由默认布局布线生成，Setup/Hold 违例 0/0。像素时钟有 PR1014 普通布线告警，实板待测。

复现时从 `project` 执行 `python tools/build.py --phase syn`、`python tools/build.py --phase pnr`，并用 `python tools/simulate.py --tests tb_panel_fix tb_uart_recovery tb_attention_welch tb_continuous_links tb_divider_exact tb_compute tb_shared_uart tb_continuous_eeg tb_page_router tb_startup_handshake tb_status_cdc tb_dac_pair` 运行对应回归。构建和仿真通过后执行 `python tools/package_three_in_one.py --build build/gowin`。
