import importlib.machinery
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "agent-kit"
loader = importlib.machinery.SourceFileLoader("agent_kit", str(SCRIPT))
spec = importlib.util.spec_from_loader("agent_kit", loader)
ak = importlib.util.module_from_spec(spec)
loader.exec_module(ak)


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


class AgentKitTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.kit, self.proj = root / "kit", root / "proj"
        self.proj.mkdir()
        write(self.kit / "plugins/workflow/core.md", "# Core\nLoad `/workflow:spec` first.\nAlso mattpocock-skills:implement.\n")
        write(self.kit / "plugins/workflow/skills/spec/SKILL.md",
              "---\nname: spec\ndescription: Write a spec. Then use nuxt-conventions:backend.\n---\nSee /workflow:commit.\n")
        write(self.kit / "plugins/workflow/skills/commit/SKILL.md", "---\nname: commit\ndescription: Commit.\n---\nBody\n")
        write(self.kit / "plugins/workflow/skills/commit/ref/notes.md", "ref to workflow:spec\n")
        write(self.kit / "plugins/nuxt-conventions/skills/backend/SKILL.md", "---\nname: backend\ndescription: API.\n---\nBody\n")

    def tearDown(self):
        self.tmp.cleanup()

    def run_kit(self, command, *extra):
        return ak.main([command, str(self.proj), *extra], kit=self.kit)

    def read(self, rel):
        return (self.proj / rel).read_text()

    def test_sync_writes_core_and_renamed_skills(self):
        self.assertEqual(self.run_kit("sync"), 0)
        agents = self.read("AGENTS.md")
        self.assertIn(ak.START, agents)
        self.assertIn("Load `workflow-spec` first.", agents)
        self.assertIn("mattpocock-skills:implement", agents)  # foreign namespace untouched
        skill = self.read(".agents/skills/workflow-spec/SKILL.md")
        self.assertIn("name: workflow-spec", skill)
        self.assertIn("nuxt-conventions-backend", skill)
        self.assertIn("See workflow-commit.", skill)
        self.assertIn("workflow-spec", self.read(".agents/skills/workflow-commit/ref/notes.md"))
        self.assertIn("name: nuxt-conventions-backend", self.read(".agents/skills/nuxt-conventions-backend/SKILL.md"))

    def test_sync_is_idempotent_and_check_passes(self):
        self.run_kit("sync")
        before = {p: p.read_bytes() for p in self.proj.rglob("*") if p.is_file()}
        self.assertEqual(self.run_kit("sync"), 0)
        self.assertEqual(before, {p: p.read_bytes() for p in self.proj.rglob("*") if p.is_file()})
        self.assertEqual(self.run_kit("check"), 0)

    def test_check_catches_drift_and_missing_files(self):
        self.run_kit("sync")
        (self.proj / ".agents/skills/workflow-spec/SKILL.md").write_text("edited")
        self.assertEqual(self.run_kit("check"), 1)
        self.run_kit("sync")
        self.assertEqual(self.run_kit("check"), 0)
        (self.proj / "AGENTS.md").write_text("# mine\n")  # core block removed
        self.assertEqual(self.run_kit("check"), 1)
        (self.proj / ".agents/skills/workflow-commit/SKILL.md").unlink()
        self.run_kit("sync")
        self.assertEqual(self.run_kit("check"), 0)

    def test_existing_agents_md_is_kept_and_block_replaced_in_place(self):
        write(self.proj / "AGENTS.md", "# My project\n\nMine.\n")
        self.run_kit("sync")
        self.assertTrue(self.read("AGENTS.md").startswith("# My project\n\nMine.\n"))
        write(self.kit / "plugins/workflow/core.md", "# Core v2\n")
        self.run_kit("sync")
        text = self.read("AGENTS.md")
        self.assertIn("Core v2", text)
        self.assertNotIn("Load `workflow-spec`", text)
        self.assertEqual(text.count(ak.START), 1)
        self.assertIn("Mine.", text)

    def test_skill_selection_and_stale_removal(self):
        self.run_kit("sync")
        self.run_kit("sync", "--plugin", "workflow", "--skill", "spec")
        self.assertTrue((self.proj / ".agents/skills/workflow-spec").is_dir())
        self.assertFalse((self.proj / ".agents/skills/workflow-commit").exists())
        self.assertFalse((self.proj / ".agents/skills/nuxt-conventions-backend").exists())
        self.assertEqual(json.loads(self.read(ak.MANIFEST))["skills"], ["workflow-spec"])

    def test_no_core_leaves_agents_md_alone(self):
        self.run_kit("sync", "--no-core")
        self.assertFalse((self.proj / "AGENTS.md").exists())
        self.assertEqual(self.run_kit("check", "--no-core"), 0)

    def test_unknown_skill_and_plugin_fail_cleanly(self):
        self.assertEqual(self.run_kit("sync", "--skill", "nope"), 2)
        self.assertEqual(self.run_kit("sync", "--plugin", "nope"), 2)

    def test_foreign_files_in_agents_dir_are_never_touched(self):
        write(self.proj / ".agents/skills/mine/SKILL.md", "mine")
        self.run_kit("sync")
        self.run_kit("sync", "--skill", "spec")
        self.assertEqual(self.read(".agents/skills/mine/SKILL.md"), "mine")


if __name__ == "__main__":
    unittest.main()
