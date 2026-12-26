# Mirract 本机 API

Mirract 运行时可以打开本机的 [API 文档](http://127.0.0.1:17890/api/docs) 和 [OpenAPI](http://127.0.0.1:17890/api/v1/openapi.json)。

## 排障

- 连不上时运行 `doctor`。它先访问 OpenAPI，再用密钥读取 USB 列表。检查 Mirract 是否运行。在「关于」页连点版本号五次，可以打开「开发者工具 → Automation API」。更改设置前先问用户。
- `devices` 为空时，检查 USB 数据线、设备信任和 Mirract 绑定。截图需要 `screen.capture` 权限和正在播放的投屏。触控需要 `device.control`、有线反控可用和对应的 `tap` 或 `swipe` 能力。
- 控制权被占用时，等它释放后再查 `status`。CLI 每个手势只申请一次 15 秒租约，并在请求结束时尝试释放。释放失败时可以等待租期结束，或由用户在 Mirract 里收回控制权。
- Duo 展开后有画面但点按无效时，检查触控桥日志选择的屏幕。旧版 Indigo 点按固定发往主屏。修复版按选中的显示器发送，内屏日志为 `panel=inner display_id=2`。[上游修复](https://github.com/RayrenSX/iPhoneMirror/blob/v1.8.6-pre3/tools/usb_touch_bridge.py#L2311-L2323)

## 命令约定

- API 地址只用 `127.0.0.1`。端口取自 `%LOCALAPPDATA%` 下的 `MirractLocal/settings.json`，标准版读 `iPhoneMirror/settings.json`，缺省为 `17890`。密钥取现有的 `IPHONEMIRROR_API_KEY`，否则使用当前 Windows 用户的 DPAPI 读取 `iPhoneMirror/automation-key.bin`。密钥和租约令牌只用于本机请求。
- `screenshot` 返回原始 PNG 的尺寸、路径和 `geometryVersion`。尺寸变化会让旧几何版本失效，换页本身不一定改变版本。
- 成功输出 JSON 到 stdout，错误输出 JSON 到 stderr。退出码 `0` 为成功，`1` 为运行失败，`2` 为用法有误。错误带 `inputStatus` 时，先看新截图再决定下一步。
