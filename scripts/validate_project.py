#!/usr/bin/env python3
"""Static project checks; these do not replace an Xcode build or device test."""
from pathlib import Path
import plistlib
import sys

root = Path(__file__).resolve().parent.parent
info = plistlib.loads((root / "iOS/Resources/Info.plist").read_bytes())
privacy = plistlib.loads((root / "iOS/Resources/PrivacyInfo.xcprivacy").read_bytes())
entitlements = plistlib.loads((root / "iOS/HealthDrinkTracker.entitlements").read_bytes())
assert info["NSHealthShareUsageDescription"].strip()
assert "NSHealthUpdateUsageDescription" not in info, "Import is read-only."
assert entitlements == {"com.apple.developer.healthkit": True}
assert privacy["NSPrivacyTracking"] is False
assert privacy["NSPrivacyCollectedDataTypes"] == []
assert (root / "Packages/TrackerCore/Package.swift").is_file()
assert any((root / "iOS").rglob("*.swift")), "App sources missing."
for source in (root / "iOS").rglob("*.swift"):
    text = source.read_text()
    if "UserDefaults" in text or "@AppStorage" in text:
        reasons = privacy.get("NSPrivacyAccessedAPITypes", [])
        assert any(item.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults" for item in reasons), "UserDefaults requires a declared API reason."
print("Project plists, read-only HealthKit entitlement and basic privacy configuration validated.")
