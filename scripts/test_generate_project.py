#!/usr/bin/env python3
"""Exercise project regeneration on temporary synthetic projects only."""
import contextlib
import io
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

import generate_project as generator


class ProjectGenerationTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.project = self.root / "HealthDrinkTracker.xcodeproj"
        self.project_file = self.project / "project.pbxproj"
        self.scheme_file = self.project / "xcshareddata/xcschemes/HealthDrinkTracker.xcscheme"
        (self.root / "iOS").mkdir()
        (self.root / "iOS/Original.swift").write_text("// Synthetic source fixture\n")
        root_patch = patch.object(generator, "ROOT", self.root)
        project_patch = patch.object(generator, "PROJECT", self.project)
        root_patch.start()
        project_patch.start()
        self.addCleanup(root_patch.stop)
        self.addCleanup(project_patch.stop)
        self.generate()

    def generate(self):
        with contextlib.redirect_stdout(io.StringIO()):
            generator.generate()

    def read(self):
        return generator.parse_project(self.project_file.read_text())

    def write(self, payload):
        self.project_file.write_text("// !$*UTF8*$!\n" + generator.encode(payload) + "\n")

    def test_settings_attributes_scheme_and_new_sources_survive(self):
        payload = self.read()
        objects = payload["objects"]
        for config in ("Debug", "Release"):
            settings = objects[generator.identifier(f"target-{config}")]["buildSettings"]
            settings.update({
                "PRODUCT_BUNDLE_IDENTIFIER": f"org.example.fixture.{config.lower()}",
                "DEVELOPMENT_TEAM": "SYNTHETIC0",
                "CODE_SIGN_STYLE": "Manual",
                "CODE_SIGN_IDENTITY[sdk=iphoneos*]": "Apple Development",
                "PROVISIONING_PROFILE_SPECIFIER": f"Fixture {config}",
                "MARKETING_VERSION": "1.2.3",
                "CURRENT_PROJECT_VERSION": "42",
            })
            # An intentionally removed setting must not return through defaults.
            del settings["SWIFT_EMIT_LOC_STRINGS"]
            objects[generator.identifier(f"project-{config}")]["buildSettings"]["SWIFT_VERSION"] = "6.0"
        project = objects[payload["rootObject"]]
        project["attributes"]["LastUpgradeCheck"] = "2600"
        project["attributes"]["TargetAttributes"][generator.identifier("target")]["DevelopmentTeam"] = "SYNTHETIC0"
        project["developmentRegion"] = "fr"
        project["knownRegions"] = ["en", "fr", "Base"]
        self.write(payload)
        original = generator.existing_configuration(self.project_file)
        self.scheme_file.write_text("<!-- Synthetic custom scheme; keep exact bytes. -->\n")
        (self.root / "iOS/Added.swift").write_text("// Synthetic added source fixture\n")
        self.generate()
        self.assertEqual(original, generator.existing_configuration(self.project_file))
        self.assertEqual(self.scheme_file.read_text(), "<!-- Synthetic custom scheme; keep exact bytes. -->\n")
        objects = self.read()["objects"]
        added_build = generator.identifier("build:iOS/Added.swift")
        self.assertIn(added_build, objects[generator.identifier("sources-phase")]["files"])
        first = self.project_file.read_bytes()
        self.generate()
        self.assertEqual(first, self.project_file.read_bytes())

    def test_xcode_bare_keys_comments_and_changed_target_id(self):
        payload = self.read()
        objects = payload["objects"]
        old_target = generator.identifier("target")
        new_target = "0123456789ABCDEF01234567"
        objects[new_target] = objects.pop(old_target)
        project = objects[payload["rootObject"]]
        project["targets"] = [new_target]
        attributes = project["attributes"]["TargetAttributes"]
        attributes[new_target] = attributes.pop(old_target)
        attributes[new_target]["DevelopmentTeam"] = "SYNTHETIC0"
        self.write(payload)
        self.scheme_file.write_text(self.scheme_file.read_text().replace(old_target, new_target))
        original_scheme = self.scheme_file.read_bytes()
        # Xcode saves ordinary identifiers unquoted and inserts section comments.
        text = re.sub(r'"([A-Za-z0-9_.]+)"', r'\1', self.project_file.read_text())
        text = text.replace("objects = {", "objects = {\n/* Begin objects section */")
        self.project_file.write_text(text)
        original = generator.existing_configuration(self.project_file)
        self.generate()
        self.assertEqual(original, generator.existing_configuration(self.project_file))
        self.assertEqual(original_scheme, self.scheme_file.read_bytes())
        self.assertIn(new_target, self.read()["objects"])
        first = self.project_file.read_bytes()
        self.generate()
        self.assertEqual(first, self.project_file.read_bytes())

    def test_invalid_or_unsupported_project_is_not_overwritten(self):
        valid = self.project_file.read_bytes()
        invalid_payload = self.read()
        invalid_payload["objects"][generator.identifier("target-Debug")]["name"] = "Custom"
        variants = ["{ objects = {", valid.decode() + "/* unfinished", generator.encode(invalid_payload)]
        for text in variants:
            with self.subTest(text=text[:30]):
                self.project_file.write_text(text)
                scheme = self.scheme_file.read_bytes()
                with self.assertRaisesRegex(ValueError, "Existing project left unchanged"):
                    self.generate()
                self.assertEqual(text, self.project_file.read_text())
                self.assertEqual(scheme, self.scheme_file.read_bytes())
        self.project_file.write_bytes(valid)


if __name__ == "__main__":
    unittest.main()
