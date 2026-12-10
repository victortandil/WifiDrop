"""Configura la firma de release con la clave fija (android/app/upload.jks) si existe."""
import sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
if "upload.jks" not in s:
    block = '''    signingConfigs {
        create("release") {
            storeFile = file("upload.jks")
            storePassword = System.getenv("WIFIDROP_KS_PASS")
            keyAlias = "wifidrop"
            keyPassword = System.getenv("WIFIDROP_KS_PASS")
        }
    }

    buildTypes {'''
    s = s.replace("    buildTypes {", block, 1)
    s = s.replace('signingConfig = signingConfigs.getByName("debug")',
                  'signingConfig = if (file("upload.jks").exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")', 1)
open(path, "w", encoding="utf-8").write(s)
print("firma OK", "release" if "upload.jks" in s else "?")
