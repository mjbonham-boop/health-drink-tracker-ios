#!/usr/bin/env python3
"""Generate the small checked-in Xcode project without third-party tooling.

Run after adding/removing iOS files. Does not modify source, signing identity,
data or credentials. project.yml is an optional equivalent XcodeGen spec.
"""
from pathlib import Path
from hashlib import sha256
import json

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "HealthDrinkTracker.xcodeproj"


def identifier(name):
    return sha256(name.encode()).hexdigest()[:24].upper()


def encode(value, depth=0):
    pad = "\t" * depth
    if isinstance(value, dict):
        lines = ["{"]
        for key, item in value.items():
            lines.append(f'{pad}\t{json.dumps(str(key))} = {encode(item, depth + 1)};')
        return "\n".join(lines) + f"\n{pad}}}"
    if isinstance(value, list):
        return "(\n" + "".join(f"{pad}\t{encode(item, depth + 1)},\n" for item in value) + pad + ")"
    if isinstance(value, int):
        return str(value)
    return json.dumps(str(value))


def generate():
    objects = {}

    def add(stable_name, isa, **kwargs):
        key = identifier(stable_name)
        objects[key] = dict(isa=isa, **kwargs)
        return key

    source_builds, resource_builds, file_refs = [], [], []
    for path in sorted((ROOT / "iOS").rglob("*")):
        if not path.is_file() or path.name.startswith("."):
            continue
        rel = path.relative_to(ROOT).as_posix()
        file_type = {
            ".swift": "sourcecode.swift",
            ".plist": "text.plist.xml",
            ".xcprivacy": "text.xml",
            ".entitlements": "text.plist.entitlements",
            ".json": "text.json",
        }.get(path.suffix, "text")
        ref = add(f"file:{rel}", "PBXFileReference", lastKnownFileType=file_type, path=rel, sourceTree="SOURCE_ROOT")
        file_refs.append(ref)
        if path.suffix == ".swift":
            source_builds.append(add(f"build:{rel}", "PBXBuildFile", fileRef=ref))
        elif path.suffix == ".xcprivacy":
            resource_builds.append(add(f"build:{rel}", "PBXBuildFile", fileRef=ref))
        # Info.plist and entitlements are build inputs, not copied resources.
    product = add("product", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex=0,
                  path="HealthDrinkTracker.app", sourceTree="BUILT_PRODUCTS_DIR")
    products_group = add("products", "PBXGroup", children=[product], name="Products", sourceTree="<group>")
    app_group = add("app-group", "PBXGroup", children=file_refs, name="iOS", sourceTree="<group>")
    main_group = add("main-group", "PBXGroup", children=[app_group, products_group], sourceTree="<group>")
    local_package = add("core-package", "XCLocalSwiftPackageReference", relativePath="Packages/TrackerCore")
    package_product = add("core-product", "XCSwiftPackageProductDependency", productName="TrackerCore")
    package_link = add("core-link", "PBXBuildFile", productRef=package_product)
    sources = add("sources-phase", "PBXSourcesBuildPhase", buildActionMask=2147483647,
                  files=source_builds, runOnlyForDeploymentPostprocessing=0)
    resources = add("resources-phase", "PBXResourcesBuildPhase", buildActionMask=2147483647,
                    files=resource_builds, runOnlyForDeploymentPostprocessing=0)
    frameworks = add("frameworks-phase", "PBXFrameworksBuildPhase", buildActionMask=2147483647,
                     files=[package_link], runOnlyForDeploymentPostprocessing=0)
    project_configs, target_configs = [], []
    for config in ["Debug", "Release"]:
        debug = config == "Debug"
        settings = {
            "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
            "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0",
            "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if debug else "-O",
            "DEBUG_INFORMATION_FORMAT": "dwarf" if debug else "dwarf-with-dsym",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)" if debug else "$(inherited)",
            "ENABLE_TESTABILITY": "YES" if debug else "NO",
            "ONLY_ACTIVE_ARCH": "YES" if debug else "NO",
        }
        project_configs.append(add(f"project-{config}", "XCBuildConfiguration", name=config, buildSettings=settings))
        target_settings = {
            "CODE_SIGN_ENTITLEMENTS": "iOS/HealthDrinkTracker.entitlements",
            "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1",
            "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "iOS/Resources/Info.plist",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
            "MARKETING_VERSION": "0.1.0", "PRODUCT_BUNDLE_IDENTIFIER": "com.example.HealthDrinkTracker",
            "PRODUCT_NAME": "$(TARGET_NAME)", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
            "SUPPORTS_MACCATALYST": "NO", "SWIFT_EMIT_LOC_STRINGS": "YES", "TARGETED_DEVICE_FAMILY": "1",
        }
        target_configs.append(add(f"target-{config}", "XCBuildConfiguration", name=config, buildSettings=target_settings))
    project_config_list = add("project-config-list", "XCConfigurationList", buildConfigurations=project_configs,
                              defaultConfigurationIsVisible=0, defaultConfigurationName="Release")
    target_config_list = add("target-config-list", "XCConfigurationList", buildConfigurations=target_configs,
                             defaultConfigurationIsVisible=0, defaultConfigurationName="Release")
    target = add("target", "PBXNativeTarget", buildConfigurationList=target_config_list,
                 buildPhases=[sources, frameworks, resources], buildRules=[], dependencies=[],
                 name="HealthDrinkTracker", packageProductDependencies=[package_product],
                 productName="HealthDrinkTracker", productReference=product, productType="com.apple.product-type.application")
    project_id = add("project", "PBXProject", attributes={
        "BuildIndependentTargetsInParallel": "YES", "LastUpgradeCheck": "1600",
        "TargetAttributes": {target: {"CreatedOnToolsVersion": "16.0", "SystemCapabilities": {
            "com.apple.HealthKit": {"enabled": 1}
        }}}
    }, buildConfigurationList=project_config_list, compatibilityVersion="Xcode 14.0", developmentRegion="en",
        hasScannedForEncodings=0, knownRegions=["en", "Base"], mainGroup=main_group,
        packageReferences=[local_package], productRefGroup=products_group, projectDirPath="", projectRoot="", targets=[target])
    payload = dict(archiveVersion=1, classes={}, objectVersion=56, objects=objects, rootObject=project_id)
    PROJECT.mkdir(parents=True, exist_ok=True)
    (PROJECT / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode(payload) + "\n")
    schemes = PROJECT / "xcshareddata" / "xcschemes"
    schemes.mkdir(parents=True, exist_ok=True)
    reference = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="HealthDrinkTracker.app" BlueprintName="HealthDrinkTracker" ReferencedContainer="container:HealthDrinkTracker.xcodeproj"/>'
    scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{reference}</BuildActionEntry></BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{reference}</BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
    (schemes / "HealthDrinkTracker.xcscheme").write_text(scheme)
    print(f"Generated Xcode project with {len(source_builds)} Swift source files and {len(resource_builds)} resources.")


if __name__ == "__main__":
    generate()
