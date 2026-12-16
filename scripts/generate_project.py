#!/usr/bin/env python3
"""Generate the small checked-in Xcode project without third-party tooling.

Run after adding/removing iOS files. Preserve existing build settings and project
attributes, including signing, bundle ID, version and build number. The optional
project.yml is a starter specification, not a settings-preserving updater.
"""
from pathlib import Path
from hashlib import sha256
import json
import re

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "HealthDrinkTracker.xcodeproj"


class OpenStepAtom(str):
    """An unquoted plist value; preserve its spelling when writing it again."""


def parse_project(text):
    """Read the OpenStep plist syntax emitted by this script and Xcode.

    Reject malformed or unsupported input before touching the existing project.
    Comments and bare keys are normal in projects saved from Xcode.
    """
    token_pattern = re.compile(
        r'\s+|//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,"]+',
        re.DOTALL,
    )
    tokens = []
    position = 0
    while position < len(text):
        match = token_pattern.match(text, position)
        if match is None:
            raise ValueError(f"Unrecognized project text at offset {position}")
        token = match.group()
        position = match.end()
        if token.startswith("/*") and not token.endswith("*/"):
            raise ValueError("Unterminated project comment")
        if not (token.isspace() or token.startswith("//") or token.startswith("/*")):
            tokens.append(token)
    position = 0

    def take(expected=None):
        nonlocal position
        if position == len(tokens):
            raise ValueError("Unexpected end of project")
        token = tokens[position]
        position += 1
        if expected is not None and token != expected:
            raise ValueError(f"Expected {expected!r}, found {token!r}")
        return token

    def value():
        token = take()
        if token == "{":
            result = {}
            while position < len(tokens) and tokens[position] != "}":
                key = value()
                if not isinstance(key, str) or key in result:
                    raise ValueError("Invalid or duplicate project key")
                take("=")
                result[key] = value()
                take(";")
            take("}")
            return result
        if token == "(":
            result = []
            while position < len(tokens) and tokens[position] != ")":
                result.append(value())
                if position < len(tokens) and tokens[position] != ")":
                    take(",")
            take(")")
            return result
        if token in ("}", "=", ";", ",", ")"):
            raise ValueError(f"Unexpected project token {token!r}")
        if token.startswith('"'):
            return json.loads(token)
        return OpenStepAtom(token)

    result = value()
    if position != len(tokens) or not isinstance(result, dict):
        raise ValueError("Expected a single project dictionary")
    return result


def existing_configuration(project_file):
    """Find settings by configuration name, independent of Xcode object IDs."""
    if not project_file.exists():
        return None
    try:
        payload = parse_project(project_file.read_text())
        objects = payload["objects"]
        project = objects[payload["rootObject"]]
        targets = [objects[key] for key in project["targets"]]
        if len(targets) != 1 or targets[0].get("name") != "HealthDrinkTracker":
            raise ValueError("This generator supports the single HealthDrinkTracker target")

        def configurations(owner):
            result = {}
            for key in objects[owner["buildConfigurationList"]]["buildConfigurations"]:
                config = objects[key]
                if "baseConfigurationReference" in config:
                    raise ValueError("Custom xcconfig references require manual project editing")
                name = config["name"]
                if name not in ("Debug", "Release") or name in result:
                    raise ValueError("This generator supports unique Debug and Release configurations")
                result[name] = config["buildSettings"]
            if set(result) != {"Debug", "Release"}:
                raise ValueError("Debug and Release configurations are required")
            return result

        target_id = project["targets"][0]
        attributes = project.get("attributes", {})
        return {
            "target_id": target_id,
            "project_settings": configurations(project),
            "target_settings": configurations(targets[0]),
            "attributes": attributes,
            "project_metadata": {key: project[key] for key in (
                "compatibilityVersion", "developmentRegion", "knownRegions"
            ) if key in project},
            "payload_metadata": {key: payload[key] for key in (
                "archiveVersion", "classes", "objectVersion"
            ) if key in payload},
        }
    except (KeyError, TypeError, ValueError) as error:
        raise ValueError(f"Existing project left unchanged: {error}") from error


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
    if isinstance(value, OpenStepAtom):
        return str(value)
    return json.dumps(str(value))


def generate():
    existing = existing_configuration(PROJECT / "project.pbxproj")
    objects = {}

    def add(stable_name, isa, **kwargs):
        # Existing schemes and target attributes refer to this identity.
        key = existing["target_id"] if existing and stable_name == "target" else identifier(stable_name)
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
        if existing:
            settings = existing["project_settings"][config]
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
        if existing:
            target_settings = existing["target_settings"][config]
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
    if existing:
        objects[project_id]["attributes"] = existing["attributes"]
        objects[project_id].update(existing["project_metadata"])
    payload = dict(archiveVersion=1, classes={}, objectVersion=56, objects=objects, rootObject=project_id)
    if existing:
        payload.update(existing["payload_metadata"])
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
    scheme_file = schemes / "HealthDrinkTracker.xcscheme"
    if not scheme_file.exists():
        scheme_file.write_text(scheme)
    print(f"Generated Xcode project with {len(source_builds)} Swift source files and {len(resource_builds)} resources.")


if __name__ == "__main__":
    generate()
