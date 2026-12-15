"""Agrega permisos y ajustes de red al AndroidManifest generado por flutter create."""
import re
import sys

path = sys.argv[1]
xml = open(path, encoding="utf-8").read()

perms = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.ACCESS_WIFI_STATE",
    "android.permission.CHANGE_WIFI_MULTICAST_STATE",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE",
    "android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION",
    "android.permission.FOREGROUND_SERVICE_MICROPHONE",
    "android.permission.FOREGROUND_SERVICE_CAMERA",
    "android.permission.MANAGE_EXTERNAL_STORAGE",
    "android.permission.SCHEDULE_EXACT_ALARM",

    "android.permission.WAKE_LOCK",
    "android.permission.RECORD_AUDIO",
    "android.permission.CAMERA",
    "android.permission.USE_BIOMETRIC",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.USE_FULL_SCREEN_INTENT",
    "android.permission.MODIFY_AUDIO_SETTINGS",
    "android.permission.BLUETOOTH_CONNECT",
    "android.permission.READ_MEDIA_IMAGES",
    "android.permission.READ_MEDIA_VIDEO",
    "android.permission.READ_MEDIA_AUDIO",
    "android.permission.REQUEST_INSTALL_PACKAGES",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
    "android.permission.VIBRATE",
]
lines = "".join(
    f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in xml
)
legacy = ('    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28"/>\n'
          '    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>\n')
if "WRITE_EXTERNAL_STORAGE" not in xml:
    lines += legacy
queries = """    <queries>
        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>
        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="http"/></intent>
        <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>
    </queries>
"""
if "<queries>" not in xml:
    lines += queries
xml = xml.replace("<application", lines + "    <application", 1)

attrs = ' android:usesCleartextTraffic="true" android:requestLegacyExternalStorage="true"'
if "usesCleartextTraffic" not in xml:
    xml = re.sub(r"<application\b", "<application" + attrs, xml, count=1)
xml = re.sub(r'android:label="[^"]*"', 'android:label="WiFiDrop"', xml, count=1)

# Aparecer en el menú "Compartir" de Android (uno o varios archivos, o texto)
share = """
            <intent-filter>
                <action android:name="android.intent.action.SEND"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="*/*"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="wifidrop"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND_MULTIPLE"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="*/*"/>
            </intent-filter>"""
if "android.intent.action.SEND" not in xml:
    xml = xml.replace("</intent-filter>", "</intent-filter>" + share, 1)

# Servicio en primer plano para recibir en segundo plano
service = """        <service
            android:name=".WifiDropService"
            android:exported="false"
            android:foregroundServiceType="connectedDevice"/>
"""
provider = """        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.wifidrop.files"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/wifidrop_paths"/>
        </provider>
"""
if "wifidrop.files" not in xml:
    service += provider
quick = """        <service
            android:name=".QuickTileService"
            android:exported="true"
            android:label="WiFiDrop"
            android:icon="@drawable/ic_qs_wifidrop"
            android:permission="android.permission.BIND_QUICK_SETTINGS_TILE">
            <intent-filter>
                <action android:name="android.service.quicksettings.action.QS_TILE"/>
            </intent-filter>
        </service>
        <receiver android:name=".WiFiDropWidget" android:exported="true" android:label="WiFiDrop">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/wifidrop_widget_info"/>
        </receiver>
"""
if "QuickTileService" not in xml:
    service += quick
notif = """        <service
            android:name=".WiFiDropNotifListener"
            android:label="WiFiDrop"
            android:exported="true"
            android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE">
            <intent-filter>
                <action android:name="android.service.notification.NotificationListenerService"/>
            </intent-filter>
        </service>
"""
if "WiFiDropNotifListener" not in xml:
    service += notif
alarm = """        <receiver android:name=".ScheduleAlarmReceiver" android:exported="false"/>
"""
if "ScheduleAlarmReceiver" not in xml:
    service += alarm
mirror = """        <service
            android:name=".MirrorService"
            android:exported="false"
            android:foregroundServiceType="mediaProjection"/>
"""
if "MirrorService" not in xml:
    service += mirror
sound = """        <service
            android:name=".SoundService"
            android:exported="false"
            android:foregroundServiceType="mediaProjection"/>
"""
if "SoundService" not in xml:
    service += sound
share = """        <service
            android:name=".ScreenShareService"
            android:exported="false"
            android:foregroundServiceType="mediaProjection"/>
"""
if "ScreenShareService" not in xml:
    service += share
callsvc = """        <service
            android:name=".CallService"
            android:exported="false"
            android:foregroundServiceType="microphone|camera"/>
"""
if "CallService" not in xml:
    service += callsvc
if "WifiDropService" not in xml:
    xml = xml.replace("</application>", service + "    </application>", 1)

# videollamadas: la app puede quedar en una ventanita (picture-in-picture)
if 'supportsPictureInPicture' not in xml:
    xml = xml.replace('android:name=".MainActivity"', 'android:name=".MainActivity"\n            android:supportsPictureInPicture="true"\n            android:resizeableActivity="true"', 1)

# Permisos "especiales" (el usuario los da a mano en Ajustes): se marcan para que el análisis no los rechace
if 'xmlns:tools=' not in xml:
    xml = xml.replace('<manifest xmlns:android="http://schemas.android.com/apk/res/android"',
                      '<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools"', 1)
special = ""
for p in ["android.permission.PACKAGE_USAGE_STATS", "android.permission.QUERY_ALL_PACKAGES"]:
    if p not in xml:
        special += f'    <uses-permission android:name="{p}" tools:ignore="ProtectedPermissions,QueryAllPackagesPermission"/>\n'
if special:
    xml = xml.replace("<application", special + "    <application", 1)

open(path, "w", encoding="utf-8").write(xml)
print("manifest OK")
