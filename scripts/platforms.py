"""Generate a separate Xcode project for the optional widget and CarPlay targets."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--widget", action="store_true")
parser.add_argument("--carplay", action="store_true")
parser.add_argument("--spec-only", action="store_true")
args = parser.parse_args()
if not args.widget and not args.carplay:
    parser.error("select --widget or --carplay")
stage = root / "build" / "platforms"
stage.mkdir(exist_ok=True, parents=True)
app = root / "EnjoyMusic"
common = (root / "project.yml").read_text()


def setting(name):
    return re.search(rf'^\s+{name}: "?([^"\n]+)"?$', common, re.M).group(1)


def plist(name, obj):
    dest = stage / name
    dest.write_bytes(plistlib.dumps(obj))
    return str(dest)


def source(name):
    return str(root / "Platforms" / (name + ".swift"))


info = plistlib.loads((app / "Info.plist").read_bytes())
base = dict(MARKETING_VERSION=setting("MARKETING_VERSION"),
            CURRENT_PROJECT_VERSION=setting("CURRENT_PROJECT_VERSION"), SWIFT_VERSION="6.0",
            GENERATE_INFOPLIST_FILE="NO", TARGETED_DEVICE_FAMILY="1,2",
            SUPPORTS_MACCATALYST="NO", CODE_SIGN_STYLE="Automatic")
bundle = setting("PRODUCT_BUNDLE_IDENTIFIER")
settings = dict(SWIFT_OBJC_BRIDGING_HEADER=str(app / "Core" / "Tone.h"),
                PRODUCT_BUNDLE_IDENTIFIER=bundle, ASSETCATALOG_COMPILER_APPICON_NAME="AppIcon",
                ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME="AccentColor")
files = [dict(path=str(app), excludes=["Info.plist"])]
targets = dict(EnjoyMusic=dict(type="application", platform="iOS", sources=files,
                               settings=dict(base=settings)))
if args.carplay:
    files.append(source("CarScene"))
    info["UIApplicationSceneManifest"] = dict(
        UIApplicationSupportsMultipleScenes=True,
        UISceneConfigurations=dict(CPTemplateApplicationSceneSessionRoleApplication=[dict(
            UISceneClassName="CPTemplateApplicationScene",
            UISceneConfigurationName="Music",
            UISceneDelegateClassName="$(PRODUCT_MODULE_NAME).CarScene")]))
    settings["CODE_SIGN_ENTITLEMENTS"] = plist("CarPlay.entitlements", {
        "com.apple.developer.carplay-audio": True,
    })
if args.widget:
    files.append(source("StationIntent"))
    extension = {k: v for k, v in info.items() if k.startswith("CFBundle")}
    extension.update(CFBundlePackageType="XPC!", NSExtension=dict(
        NSExtensionPointIdentifier="com.apple.widgetkit-extension"))
    targets["MusicWidget"] = dict(type="app-extension", platform="iOS",
        sources=[source("StationIntent"), source("ListeningWidget")],
        settings=dict(base=dict(PRODUCT_BUNDLE_IDENTIFIER=bundle+".widget",
          SWIFT_ACTIVE_COMPILATION_CONDITIONS="$(inherited) WIDGET_EXTENSION",
          APPLICATION_EXTENSION_API_ONLY="YES", SKIP_INSTALL="YES",
          INFOPLIST_FILE=plist("Widget.plist", extension))))
    targets["EnjoyMusic"]["dependencies"] = [dict(target="MusicWidget", embed=True)]
settings["INFOPLIST_FILE"] = plist("Application.plist", info)
spec = dict(name="Listening", options=dict(deploymentTarget=dict(iOS="17.0"), developmentLanguage="zh-Hans"),
            settings=dict(base=base), targets=targets,
            schemes=dict(EnjoyMusic=dict(build=dict(targets={"EnjoyMusic":"all"}))))
(stage / "project.json").write_text(json.dumps(spec, indent=2))
if not args.spec_only:
    subprocess.run(["xcodegen","generate","--spec","project.json"], cwd=stage, check=True)
