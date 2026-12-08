from pathlib import Path
import re
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent.parent
gradle_file = root / 'android/app/build.gradle.kts'
text, count = re.subn(
    r'applicationId\s*=\s*"[^"]+"',
    'applicationId = "com.hangyeolseed.farmfinder"',
    gradle_file.read_text(encoding='utf-8'),
)
if count != 1:
    raise RuntimeError('Expected one generated Android application ID')
gradle_file.write_text(text, encoding='utf-8')

android = 'http://schemas.android.com/apk/res/android'
ET.register_namespace('android', android)
for manifest_file in (root / 'android/app/src').glob('*/AndroidManifest.xml'):
    tree = ET.parse(manifest_file)
    manifest = tree.getroot()
    app = manifest.find('application')
    if app is not None:
        app.set(f'{{{android}}}usesCleartextTraffic', 'false')
        if manifest_file.parent.name == 'main':
            app.set(f'{{{android}}}label', 'FarmFinder')
            app.set(f'{{{android}}}allowBackup', 'false')
    tree.write(manifest_file, encoding='utf-8', xml_declaration=True)

# Register an external ephemeral browser channel; never embed Google's sign-in page.
gradle_file.write_text(
    gradle_file.read_text(encoding='utf-8')
    + '\ndependencies { implementation("androidx.browser:browser:1.9.0") }\n',
    encoding='utf-8',
)
activities = list((root / 'android/app/src/main').rglob('MainActivity.kt'))
if len(activities) != 1:
    raise RuntimeError('Expected one Android activity')
activities[0].write_text(
    (root / 'tool/native/MainActivity.kt').read_text(encoding='utf-8'),
    encoding='utf-8',
)
(activities[0].parent / 'SearchKeepAliveService.kt').write_text(
    (root / 'tool/native/SearchKeepAliveService.kt').read_text(encoding='utf-8'),
    encoding='utf-8',
)

main_manifest = root / 'android/app/src/main/AndroidManifest.xml'
tree = ET.parse(main_manifest)
manifest = tree.getroot()
existing_perms = {
    el.get(f'{{{android}}}name')
    for el in manifest.findall('uses-permission')
}
for perm in [
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
    'android.permission.WAKE_LOCK',
    'android.permission.POST_NOTIFICATIONS',
]:
    if perm not in existing_perms:
        ET.SubElement(manifest, 'uses-permission', {f'{{{android}}}name': perm})

app = manifest.find('application')
if app is not None:
    svc_name = 'com.hangyeolseed.farmfinder_app.SearchKeepAliveService'
    has_svc = any(el.get(f'{{{android}}}name') == svc_name for el in app.findall('service'))
    if not has_svc:
        ET.SubElement(
            app,
            'service',
            {
                f'{{{android}}}name': svc_name,
                f'{{{android}}}exported': 'false',
                f'{{{android}}}foregroundServiceType': 'dataSync',
            },
        )

queries = manifest.find('queries')
if queries is None:
    queries = ET.SubElement(manifest, 'queries')
for package in ['com.android.chrome', 'com.chrome.beta', 'com.chrome.dev', 'com.chrome.canary']:
    ET.SubElement(queries, 'package', {f'{{{android}}}name': package})
tree.write(main_manifest, encoding='utf-8', xml_declaration=True)
print('Standalone HTTPS-only FarmFinder Android package prepared.')
