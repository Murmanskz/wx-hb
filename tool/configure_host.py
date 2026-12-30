"""只改动 Actions 刚生成的宿主和临时工作副本，不需要本机平台工程。"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET


def android():
    main = Path('android/app/src/main')
    manifest = main / 'AndroidManifest.xml'
    namespace = 'http://schemas.android.com/apk/res/android'
    ET.register_namespace('android', namespace)
    attr = '{' + namespace + '}'
    tree = ET.parse(manifest)
    root = tree.getroot()
    app = root.find('application')
    app.set(attr + 'label', '邻聊')
    # 不将本机身份、历史和附件随 Android 自动云备份迁移。
    app.set(attr + 'allowBackup', 'false')
    app.set(attr + 'fullBackupContent', 'false')
    app.set(attr + 'dataExtractionRules', '@xml/local_only')
    rules = ET.Element('data-extraction-rules')
    for channel in ('cloud-backup', 'device-transfer'):
        element = ET.SubElement(rules, channel)
        for domain in ('root', 'file', 'database', 'sharedpref', 'external',
                       'device_root', 'device_file', 'device_database', 'device_sharedpref'):
            ET.SubElement(element, 'exclude', domain=domain, path='.')
    target = main / 'res/xml/local_only.xml'
    target.parent.mkdir(parents=True, exist_ok=True)
    ET.indent(rules)
    ET.ElementTree(rules).write(target, encoding='utf-8', xml_declaration=True)
    for permission in ('INTERNET', 'ACCESS_NETWORK_STATE', 'CHANGE_NETWORK_STATE',
                       'RECORD_AUDIO', 'CAMERA', 'MODIFY_AUDIO_SETTINGS'):
        root.insert(0, ET.Element('uses-permission', {attr + 'name': 'android.permission.' + permission}))
    # 无摄像头/麦克风的设备仍可使用文字聊天。相册交给系统选择器，不索取媒体库权限。
    for feature in ('camera', 'camera.autofocus', 'microphone'):
        root.insert(0, ET.Element('uses-feature', {
            attr + 'name': 'android.hardware.' + feature, attr + 'required': 'false',
        }))
    ET.indent(tree)
    tree.write(manifest, encoding='utf-8', xml_declaration=True)


def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')


def adapt_recorder(path):
    # Flutter 的 StandardMethodCodec 将 Dart Map 解为映射。不能用 Record 的下标取参。
    source = path.read_text()
    def replace(old, new):
        nonlocal source
        if source.count(old) != 1:
            raise ValueError(f'录音插件结构变化：{old}')
        source = source.replace(old, new)

    replace('const args = call.args as Record<string, Object>;\n    '
            "const recorderId = args?.['recorderId'] as string;",
            "const recorderId: string = call.argument('recorderId');\n"
            "    if (!recorderId) {\n"
            "      result.error('missing_recorder_id', 'Missing recorderId', null);\n"
            "      return;\n    }")
    replace('this.onStart(recorderId, args, result);', 'this.onStart(recorderId, call, result);')
    replace('args: Record<string, Object>,', 'call: MethodCall,')
    replace("args?.['request'] as boolean ?? true", "(call.argument('request') as boolean) ?? true")
    replace("args?.['encoder'] as string", "call.argument('encoder') as string")
    for key in ('path', 'encoder', 'bitRate', 'sampleRate', 'numChannels'):
        kind = 'string' if key in ('path', 'encoder') else 'number'
        replace(f"args['{key}'] as {kind}", f"call.argument('{key}') as {kind}")
    replace('this.startRecording(rec, path, encoder, bitRate, sampleRate, numChannels)',
            "if (!path) {\n      result.error('missing_path', 'Missing output path', null);\n"
            "      return;\n    }\n"
            '    this.startRecording(rec, path, encoder, bitRate, sampleRate, numChannels)')
    replace("result.error('start_failed', err.message, null);",
            "result.error(`start_failed_${(err as BusinessError).code ?? 0}`, err.message, null);")
    source = "import type { BusinessError } from '@kit.BasicServicesKit';\n" + source
    path.write_text(source)


def adapt_call_capture(engine):
    # 已锁定的适配器会吞掉单条音轨创建异常。权限检查保持在两条采集路径之前。
    source = engine.read_text()
    marker = 'const stream: MediaStream = await this.createUserMediaStream(constraints);'
    if source.count(marker) != 1:
        raise ValueError('鸿蒙 WebRTC 采集入口变化，请核对原生接口')
    replacement = '''let stream: MediaStream;
            try {
                stream = this.createUserMediaStream(constraints);
                const missingAudio = constraints?.audio !== undefined && constraints.audio !== false &&
                    stream.getAudioTracks().length === 0;
                const missingVideo = constraints?.video !== undefined && constraints.video !== false &&
                    stream.getVideoTracks().length === 0;
                if (missingAudio || missingVideo) {
                    stream.getTracks().forEach((track: MediaStreamTrack) => track.stop());
                    throw new Error('Missing requested track');
                }
            } catch (captureError) {
                Log.w(TAG, 'Factory capture incomplete; retry via MediaDevices');
                stream = await this.ensureMediaDevices().getUserMedia(constraints);
            }'''
    engine.write_text(source.replace(marker, replacement))


PERMISSION_REF = 'c93847f008e387647311f4036bc705a4fc0b9560'
PERMISSION_REPO = 'https://gitcode.com/CPF-Flutter/flutter_permission_handler.git'


def permission_plugin():
    name = 'permission_handler_ohos'
    vendor = Path('vendor')
    vendor.mkdir(exist_ok=True)
    target = vendor / name
    marker = target / '.source-ref'
    required = ('pubspec.yaml', 'ohos/oh-package.json5', 'ohos/src/main')
    if (marker.is_file() and marker.read_text().strip() == PERMISSION_REF
            and all((target / p).exists() for p in required)):
        print('使用已缓存的鸿蒙权限插件', PERMISSION_REF, flush=True)
        return str(target)
    if target.exists():
        raise RuntimeError('权限插件缓存不完整或版本不匹配，请清除此项 Actions 缓存')
    # pub 的 git 依赖会执行 clone --mirror。只获取锁定的快照，失败时丢弃整个临时仓库。
    for attempt in range(1, 5):
        try:
            with tempfile.TemporaryDirectory(dir=vendor) as tmp:
                def git(*args):
                    return subprocess.check_output(['git', '-c', 'http.version=HTTP/1.1', *args],
                                                   cwd=tmp, timeout=120, text=True).strip()
                git('init', '-q')
                git('fetch', '--no-tags', '--depth=1', PERMISSION_REPO, PERMISSION_REF)
                if git('rev-parse', 'FETCH_HEAD') != PERMISSION_REF:
                    raise RuntimeError('权限插件提交校验失败')
                git('checkout', 'FETCH_HEAD', '--', f'{name}/pubspec.yaml', f'{name}/ohos')
                source = Path(tmp) / name
                if not all((source / p).exists() for p in required):
                    raise RuntimeError('权限插件缺少原生文件')
                (source / '.source-ref').write_text(PERMISSION_REF)
                source.rename(target)
                return str(target)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            if attempt == 4:
                raise
            delay = 3 * 2 ** (attempt - 1)
            print(f'权限插件下载中断（{attempt}/4），{delay} 秒后重试', flush=True)
            time.sleep(delay)


def ohos_dependencies():
    # 直接依赖各端实现，不能只写 overrides，否则 Flutter 不会自动注册非默认平台插件。
    repo = 'https://gitcode.com/CPF-Flutter/flutter_packages.git'
    plugins = {}
    for name, ref in {
        'path_provider': 'd4e49daa0acbd0bc419d58b1da27d64d44fab54b',
        'image_picker': '1af98579e1a95d4fca19e422d26f5b6856ac38ba',
        'video_player': '019f37559c0f359763910cf3cc1489092747d02e',
    }.items():
        plugins[name + '_ohos'] = {'git': {
            'url': repo, 'ref': ref, 'path': f'packages/{name}/{name}_ohos',
        }}
    plugins['permission_handler_ohos'] = {'path': permission_plugin()}
    # 在运行器内适配锁定版本，不改全局 pub 缓存或其他项目。
    recorder = Path('vendor/record_ohos')
    ref = '4396313abb9aa24271bc30a2a6f85415480825f4'
    subprocess.run(['git', 'clone', '--no-checkout',
                    'https://github.com/iptton-ai/record_ohos.git', str(recorder)], check=True)
    subprocess.run(['git', 'checkout', '--detach', ref], cwd=recorder, check=True)
    adapt_recorder(recorder / 'ohos/src/main/ets/RecordPlugin.ets')
    plugins['record_ohos'] = {'path': str(recorder)}
    rtc = Path('vendor/flutter_webrtc')
    subprocess.run(['git', 'clone', '--no-checkout',
                    'https://github.com/myxk1792/flutter-webrtc.git', str(rtc)], check=True)
    subprocess.run(['git', 'checkout', '--detach', 'b6fe31f6928d831d4ab81b2f56c6e67eb8140301',
                    ], cwd=rtc, check=True)
    adapt_call_capture(rtc / 'ohos/src/main/ets/components/flutter_webrtc/engine/NativeWebRTCEngine.ets')
    pubspec = Path('pubspec.yaml')
    source = pubspec.read_text()
    marker = '\ndependencies:\n'
    if source.count(marker) != 1:
        raise ValueError('未找到唯一 dependencies 块')
    additions = ''.join(f'  {name}: {json.dumps(spec)}\n' for name, spec in plugins.items())
    pubspec.write_text(source.replace(marker, marker + additions))
    # video_player_ohos 通过相对路径引用同仓的代码生成器，使用等版 pub 包避免路径冲突。
    overrides = {
        'pigeon': '26.0.5',
        'flutter_webrtc': {'path': str(rtc)},
    }
    with Path('pubspec_overrides.yaml').open('x') as stream:
        json.dump({'dependency_overrides': overrides}, stream, indent=2)


def ohos():
    main = Path('ohos/entry/src/main')
    path = main / 'module.json5'
    # 当前固定模板仅在 requestPermissions 数组含 JSON5 尾逗号。
    config = json.loads(re.sub(r',\s*\]', ']', path.read_text()))
    module = config['module']
    # 鸿蒙默认不启用 BackupExtensionAbility；模板变更时阻止自动加入数据备份。
    if any(extension.get('type') == 'backup' for extension in module.get('extensionAbilities', [])):
        raise ValueError('鸿蒙宿主启用了备份能力，需先排除身份、消息和附件')
    permissions = module.setdefault('requestPermissions', [])
    for name in ('ohos.permission.INTERNET', 'ohos.permission.GET_NETWORK_INFO'):
        if not any(item['name'] == name for item in permissions):
            permissions.append({'name': name})
    reasons = {
        'CAMERA': ('拍照、拍摄视频或视频通话时使用相机', 'Use the camera for photos, videos and video calls.'),
        'MICROPHONE': ('录制语音、拍摄视频或通话时使用麦克风', 'Use the microphone for voice messages, videos and calls.'),
    }
    for perm in reasons:
        permissions.append({
            'name': 'ohos.permission.' + perm,
            'reason': '$string:lan_' + perm.lower(),
            'usedScene': {'abilities': [module['mainElement']], 'when': 'inuse'},
        })
    write_json(path, config)

    for root, label in [(main, 'EntryAbility_label'), (Path('ohos/AppScope'), 'app_name')]:
        for locale in ['base', 'zh_CN', 'en_US']:
            path = root / 'resources' / locale / 'element/string.json'
            if locale != 'base' and not path.exists():
                continue
            resources = json.loads(path.read_text())
            for item in resources['string']:
                if item['name'] == label:
                    item['value'] = '邻聊'
            if root == main:
                for permission, texts in reasons.items():
                    resources['string'].append({'name': 'lan_' + permission.lower(),
                                                'value': texts[1 if locale == 'en_US' else 0]})
            write_json(path, resources)

    ability = main / 'ets/entryability/EntryAbility.ets'
    source = ability.read_text()
    marker = 'GeneratedPluginRegistrant.registerWith(flutterEngine)'
    if source.count(marker) != 1:
        raise ValueError('Flutter 模板 EntryAbility 已变化，请重新核对录音插件上下文')
    source = source.replace(marker, marker + ';\n    RecordPlugin.abilityContext = this.context')
    ability.write_text("import RecordPlugin from 'record_ohos';\n" + source)
    ohos_dependencies()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('platform', choices=['android', 'ohos'])
    if parser.parse_args().platform == 'android':
        android()
    else:
        ohos()
