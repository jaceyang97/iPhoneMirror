# Vercel CLI 设计笔记

参考 [Vercel CLI Design System](https://github.com/vercel/vercel/blob/main/packages/cli/.agents/skills/cli-ux/SKILL.md)。Vercel 的原则是先确认操作对象和结果，再设计参数和输出。

- 只有一台 USB 设备时允许直接截图。有歧义时用 `devices` 选设备。触控总要指定设备 ID 和截图版本。
- 帮助离线显示。成功结果和错误分流，避免破坏脚本管道。Vercel 用 `--json` 选择机器格式，Mirract 的命令默认输出 JSON。
- API 接收手势、释放租约、手机界面变化是不同事件。命令只报告它看到的结果，调用方用下一帧核对界面。
- 保持命令名、参数和 JSON 字段兼容。改触控逻辑时验证多设备、旧截图和释放失败。
