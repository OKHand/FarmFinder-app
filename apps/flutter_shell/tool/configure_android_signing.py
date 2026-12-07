import os
from pathlib import Path

root = Path(__file__).resolve().parent.parent
for name in ('FARMFINDER_ANDROID_KEYSTORE', 'FARMFINDER_ANDROID_PASSWORD_FILE'):
    if not os.environ.get(name) or not Path(os.environ[name]).is_file():
        raise RuntimeError('Protected Android signing identity was not restored')

gradle_file = root / 'android/app/build.gradle.kts'
text = gradle_file.read_text(encoding='utf-8')
old = 'signingConfig = signingConfigs.getByName("debug")'
if text.count(old) != 1:
    raise RuntimeError('Unexpected release signing configuration')
text = text.replace(old, 'signingConfig = signingConfigs.getByName("farmfinderRelease")')
config = '''
    signingConfigs {
        create("farmfinderRelease") {
            storeFile = file(System.getenv("FARMFINDER_ANDROID_KEYSTORE"))
            storePassword = file(System.getenv("FARMFINDER_ANDROID_PASSWORD_FILE")).readText().trim()
            keyAlias = "farmfinder-release"
            keyPassword = storePassword
            storeType = "PKCS12"
        }
    }
'''
if text.count('android {') != 1:
    raise RuntimeError('Unexpected Android build layout')
gradle_file.write_text(text.replace('android {', 'android {' + config, 1), encoding='utf-8')
properties = root / 'android/gradle.properties'
properties.write_text(
    properties.read_text(encoding='utf-8') + '\norg.gradle.configuration-cache=false\n',
    encoding='utf-8',
)
print('FarmFinder release signing configured; debug signing removed.')
