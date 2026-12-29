"""原生构建前检查目标端插件，避免成功打包后真机才出现 MissingPluginException。"""
import json
from pathlib import Path
import sys


platform = sys.argv[1]
manifest = json.loads(Path('.flutter-plugins-dependencies').read_text())
registered = {entry['name'] for entry in manifest['plugins'][platform]}
expected = {f'{name}_{platform}' for name in (
    'image_picker', 'video_player', 'permission_handler', 'record', 'path_provider',
)} | {'flutter_webrtc'}
missing = expected - registered
if missing:
    raise SystemExit(f'{platform} 缺少原生插件：{sorted(missing)}；已注册：{sorted(registered)}')
print(f'{platform} 原生插件：{sorted(registered)}')
