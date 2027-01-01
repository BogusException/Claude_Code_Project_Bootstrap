"""Linux regression tests: no user HOME override or real remote publication."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
REAL_GIT = shutil.which("git")
REAL_PYTHON = shutil.which("python3")
BASE_ENV = {
    **os.environ,
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_AUTHOR_NAME": "Bootstrap test",
    "GIT_AUTHOR_EMAIL": "test@example.invalid",
    "GIT_COMMITTER_NAME": "Bootstrap test",
    "GIT_COMMITTER_EMAIL": "test@example.invalid",
    "STY": "isolated-test",
}

def command(*args, cwd=None, env=None, data=None, ok=True):
    environment = {**BASE_ENV, **(env or {})}
    environment = {key: value for key, value in environment.items() if value is not None}
    result = subprocess.run(
        list(map(str, args)), cwd=cwd, env=environment,
        input=data, text=True, capture_output=True, timeout=45,
    )
    if ok and result.returncode:
        raise AssertionError(f"{args[0:3]} exited {result.returncode}: {result.stderr[-3000:]}\n{result.stdout[-1000:]}")
    return result

def git(path, *args, **kwargs):
    return command(REAL_GIT, "-C", path, *args, **kwargs)

def fixture_repo(path):
    path.mkdir(parents=True)
    git(path, "init", "-q", "-b", "main")
    (path/"README.md").write_text("seed\n")
    git(path, "add", "README.md")
    git(path, "commit", "-qm", "Initial project scaffold")
    return path

def snapshot(path):
    if not path.exists():
        return None
    if path.is_file():
        s = path.stat()
        return s.st_mode, s.st_mtime_ns, hashlib.sha256(path.read_bytes()).hexdigest()
    return sorted(p.name for p in path.iterdir())

class ReliabilityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-regression-")
        self.base = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def shell(self, text, *args, **kwargs):
        return command("bash", "-c", 'set -euo pipefail; source "$1/bootstrap.sh"; TEMPLATE_DIR="$1/templates/claude-code"; shift; '+text,
                       "test", ROOT, *args, **kwargs)

    def test_dry_run_writes_nothing(self):
        work = self.base/"work"; work.mkdir()
        result = command("bash", ROOT/"bootstrap.sh", "--dry-run", "--agent=none", "sample",
                         cwd=work, env={"MKPROJ_REPOSITORIES_DIR":str(self.base/"repos")})
        self.assertIn("DRY RUN", result.stdout)
        self.assertEqual(list(work.iterdir()), [])
        self.assertFalse((self.base/"repos").exists())

    def test_invalid_new_options(self):
        for options in [("--agent=unknown",),("--agent=codex","--agent=none"),
                        ("--doctor","--no-global"),("--dry-run","--test"),
                        ("--test","--agent=none"),("--no-global","--no-global")]:
            with self.subTest(options=options):
                result = command("bash",ROOT/"bootstrap.sh",*options,cwd=self.base,ok=False)
                self.assertNotEqual(result.returncode,0)
                self.assertEqual(list(self.base.iterdir()), [])

    def test_isolated_test_never_pushes_or_changes_user_globals(self):
        sensitive = [Path.home()/".bashrc",Path.home()/".claude/settings.json",
                     Path.home()/"bin/mkproj",Path.home()/"Repositories"]
        before = [snapshot(p) for p in sensitive]
        wrappers = self.base/"bin"; wrappers.mkdir()
        marker = self.base/"push-attempt"
        (wrappers/"git").write_text(
            '#!/bin/bash\nfor arg in "$@"; do if [[ "$arg" == push ]]; then touch "'+str(marker)+'"; exit 91; fi; done\nexec "'+REAL_GIT+'" "$@"\n')
        (wrappers/"git").chmod(0o755)
        result = command("bash",ROOT/"bootstrap.sh","--test",cwd=self.base,
                         env={"TMPDIR":str(self.base),"PATH":str(wrappers)+":"+os.environ["PATH"]})
        self.assertIn("All checks passed",result.stdout)
        self.assertFalse(marker.exists())
        self.assertEqual([snapshot(p) for p in sensitive],before)
        self.assertEqual(list(self.base.glob("mkproj-test.*")),[])

    def test_failure_cleans_test_artifacts_and_reports_phase(self):
        wrappers=self.base/"bin"; wrappers.mkdir()
        (wrappers/"python3").write_text(
            '#!/bin/bash\nif [[ "$1" == -m && "$2" == venv ]]; then exit 7; fi\nexec "'+REAL_PYTHON+'" "$@"\n')
        (wrappers/"python3").chmod(0o755)
        result=command("bash",ROOT/"bootstrap.sh","--test",cwd=self.base,
                       env={"TMPDIR":str(self.base),"PATH":str(wrappers)+":"+os.environ["PATH"]},ok=False)
        self.assertEqual(result.returncode,7)
        self.assertIn("phase python",result.stderr)
        self.assertEqual(list(self.base.glob("mkproj-test.*")),[])

    def test_bare_collision_preserves_destination(self):
        bare=self.base/"existing.git"
        command(REAL_GIT,"init","--bare","-q",bare)
        before=snapshot(bare/"config")
        result=self.shell('PROJECT_DIR="$1/project"; SETUP_LOCAL_REPO=true; BARE_REPO="$1/existing.git"; check_repo_destination',
                          self.base,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn("collision",result.stderr)
        self.assertEqual(snapshot(bare/"config"),before)
        self.assertFalse((self.base/"project").exists())

    def test_mismatched_origin_is_never_rewritten(self):
        repo=fixture_repo(self.base/"project")
        git(repo,"remote","add","origin",str(self.base/"other.git"))
        before=(repo/".git/config").read_bytes()
        result=self.shell('PROJECT_DIR="$1"; SETUP_LOCAL_REPO=true; BARE_REPO="$2"; check_repo_destination',
                          repo,self.base/"new.git",ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual((repo/".git/config").read_bytes(),before)

    def test_matching_origin_can_resume_with_remote_tracking_refs(self):
        repo=fixture_repo(self.base/"project"); bare=self.base/"origin.git"
        command(REAL_GIT,"init","--bare","-q",bare)
        git(repo,"remote","add","origin",str(bare));git(repo,"push","-qu","origin","main")
        self.shell('PROJECT_DIR="$1"; SETUP_LOCAL_REPO=true; BARE_REPO="$2"; check_repo_destination',
                   repo,bare)

    def test_real_commits_dirty_index_and_detached_head_are_refused(self):
        for kind in ["real","dirty","staged","detached"]:
            with self.subTest(kind=kind):
                repo=fixture_repo(self.base/kind)
                if kind in ["real","dirty","staged"]:
                    (repo/"README.md").write_text("changed\n")
                if kind in ["real","staged"]:git(repo,"add","README.md")
                if kind=="real":git(repo,"commit","-qm","Real project work")
                if kind=="detached":git(repo,"checkout","--detach","-q")
                result=self.shell('PROJECT_DIR="$1"; check_project_repo',repo,ok=False)
                self.assertNotEqual(result.returncode,0)

    def test_nested_repo_and_non_bare_destination_are_refused(self):
        parent=fixture_repo(self.base/"parent")
        result=self.shell('PROJECT_DIR="$1/child"; check_project_repo',parent,ok=False)
        self.assertNotEqual(result.returncode,0)
        result=self.shell('PROJECT_DIR="$1/new"; SETUP_LOCAL_REPO=true; BARE_REPO="$1/parent"; check_repo_destination',
                          self.base,ok=False)
        self.assertNotEqual(result.returncode,0)

    def test_forced_private_index_entries_are_rejected(self):
        repo=fixture_repo(self.base/"project")
        git(repo,"config","core.hooksPath",str(ROOT/"templates/claude-code/git-hooks"))
        head=git(repo,"rev-parse","HEAD").stdout
        shutil.copy(ROOT/"templates/claude-code/project/.gitignore",repo/".gitignore")
        paths=["runtime.log","build/probe","responses/private.txt","responses/private\nname.txt","backups/config.bak",
               ".venv/probe","secrets/key.pem",".env",".env.production",
               ".claude/settings.local.json",".codex/auth.json","responses/.gitkeep"]
        for path in paths:
            with self.subTest(path=path):
                item=repo/path;item.parent.mkdir(parents=True,exist_ok=True);item.write_text("private\n")
                git(repo,"add","-f","--",path)
                result=git(repo,"commit","-qm","must be rejected",ok=False)
                self.assertNotEqual(result.returncode,0)
                self.assertIn("Refusing private path",result.stderr)
                self.assertEqual(git(repo,"rev-parse","HEAD").stdout,head)
                git(repo,"reset","-q","HEAD","--",path)
                item.unlink()
        (repo/".env.example").write_text("KEY=\n")
        git(repo,"add",".env.example");git(repo,"commit","-qm","Track safe example")

    def test_pre_push_catches_private_content_removed_in_later_commit(self):
        repo=fixture_repo(self.base/"project");bare=self.base/"remote.git"
        command(REAL_GIT,"init","--bare","-q",bare)
        git(repo,"remote","add","origin",str(bare));git(repo,"push","-q","origin","main")
        before=command(REAL_GIT,"--git-dir="+str(bare),"rev-parse","main").stdout
        private=repo/"responses/private.txt";private.parent.mkdir();private.write_text("private")
        git(repo,"add","-f","responses/private.txt");git(repo,"commit","-qm","Unsafe old commit")
        git(repo,"rm","-q","responses/private.txt");git(repo,"commit","-qm","Remove private file")
        git(repo,"config","core.hooksPath",str(ROOT/"templates/claude-code/git-hooks"))
        result=git(repo,"push","origin","main",ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn("Refusing private path",result.stderr)
        self.assertEqual(command(REAL_GIT,"--git-dir="+str(bare),"rev-parse","main").stdout,before)

    def auto_fixture(self):
        repo=fixture_repo(self.base/"project");bare=self.base/"remote.git"
        command(REAL_GIT,"init","--bare","-q",bare)
        git(repo,"remote","add","origin",str(bare));git(repo,"push","-qu","origin","main")
        shutil.copytree(ROOT/"templates/claude-code/git-hooks",repo/".githooks")
        git(repo,"add",".githooks");git(repo,"commit","-qm","Install guards")
        return repo,bare

    def test_auto_commit_never_stages_unrelated_files(self):
        repo,_=self.auto_fixture()
        head=git(repo,"rev-parse","HEAD").stdout
        (repo/"README.md").write_text("unstaged\n")
        (repo/"unrelated.txt").write_text("untracked")
        command("bash",ROOT/"templates/claude-code/claude/hooks/auto-commit.sh",env={"CLAUDE_PROJECT_DIR":str(repo)})
        self.assertEqual(git(repo,"rev-parse","HEAD").stdout,head)
        self.assertEqual(git(repo,"diff","--cached","--name-only").stdout,"")

    def test_auto_commit_staged_only_and_push_failure_is_visible(self):
        repo,bare=self.auto_fixture()
        (repo/"task.txt").write_text("intended")
        (repo/"unrelated.txt").write_text("leave alone")
        git(repo,"add","task.txt")
        command("bash",ROOT/"templates/claude-code/claude/hooks/auto-commit.sh",env={"CLAUDE_PROJECT_DIR":str(repo)})
        self.assertEqual(git(repo,"show","--format=","--name-only","HEAD").stdout.strip(),"task.txt")
        self.assertIn("unrelated.txt",git(repo,"status","--short").stdout)
        git(repo,"remote","set-url","origin",str(self.base/"missing.git"))
        (repo/"task.txt").write_text("next")
        git(repo,"add","task.txt")
        result=command("bash",ROOT/"templates/claude-code/claude/hooks/auto-commit.sh",
                       env={"CLAUDE_PROJECT_DIR":str(repo)},ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn("does not appear",result.stderr)

    def test_backup_failure_leaves_original_untouched(self):
        config=self.base/"config";config.write_text("original")
        result=self.shell('cp() { return 86; }; replace_config "$1" "replacement"',config,ok=False)
        self.assertEqual(result.returncode,86)
        self.assertEqual(config.read_text(),"original")

    def test_global_opt_in_preserves_status_and_file_modes(self):
        global_root=self.base/"global";(global_root/".claude").mkdir(parents=True)
        settings=global_root/".claude/settings.json"
        settings.write_text(json.dumps({"statusLine":{"type":"command","command":"my-status"},"hooks":{}}))
        settings.chmod(0o600)
        bashrc=global_root/".bashrc";bashrc.write_text("# original\n");bashrc.chmod(0o640)
        self.shell('CONFIGURE_GLOBAL=false; phase7_global "$1"',global_root)
        self.assertEqual(list(global_root.rglob("*.bak")),[])
        self.shell('CONFIGURE_GLOBAL=true; phase7_global "$1"',global_root)
        self.assertEqual(json.loads(settings.read_text())["statusLine"]["command"],"my-status")
        self.assertEqual(stat.S_IMODE(settings.stat().st_mode),0o600)
        self.assertEqual(stat.S_IMODE(bashrc.stat().st_mode),0o640)
        backups=list(global_root.rglob("*.bak"));self.assertEqual(len(backups),2)
        self.shell('CONFIGURE_GLOBAL=true; phase7_global "$1"',global_root)
        self.assertEqual(len(list(global_root.rglob("*.bak"))),2)
        self.shell('TEST_MODE=true; CONFIGURE_GLOBAL=true; phase7_global "$1"',global_root)
        self.assertEqual(len(list(global_root.rglob("*.bak"))),2)

    def test_launcher_failure_preserves_old_command(self):
        fake=self.base/"app";fake.mkdir()
        (fake/"bootstrap.sh").write_text("#!/bin/bash\nexit 23\n")
        (fake/"bootstrap.sh").chmod(0o755)
        bin_dir=self.base/"bin";bin_dir.mkdir()
        old=bin_dir/"mkproj";old.write_text("old launcher\n");old.chmod(0o750)
        result=command("bash","-c",
            'set -euo pipefail; source "$1/install.sh"; BOOTSTRAP_DIR="$2"; BIN_DIR="$3"; LAUNCHER="$BIN_DIR/mkproj"; install_launcher',
            "test",ROOT,fake,bin_dir,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(old.read_text(),"old launcher\n")
        self.assertEqual(stat.S_IMODE(old.stat().st_mode),0o750)
        self.assertEqual(list(bin_dir.glob(".mkproj-launcher.*")),[])

    def test_launcher_quoted_paths_backups_and_legacy_alias(self):
        fake=self.base/"app's space";fake.mkdir()
        (fake/"bootstrap.sh").write_text("#!/bin/bash\n[[ \"$1\" == --help ]]\n")
        (fake/"bootstrap.sh").chmod(0o755)
        bin_dir=self.base/"bin";bin_dir.mkdir()
        old=bin_dir/"mkproj";old.write_text("old launcher\n");old.chmod(0o750)
        legacy=bin_dir/"proj";legacy.write_text("legacy\n")
        command("bash","-c",
            'set -euo pipefail; source "$1/install.sh"; BOOTSTRAP_DIR="$2"; BIN_DIR="$3"; LAUNCHER="$BIN_DIR/mkproj"; install_launcher',
            "test",ROOT,fake,bin_dir)
        command(old,"--help")
        self.assertEqual(legacy.read_text(),"legacy\n")
        backups=list((bin_dir/"backups").glob("mkproj.*.bak"))
        self.assertEqual(len(backups),1)
        self.assertEqual(backups[0].read_text(),"old launcher\n")
        self.assertEqual(stat.S_IMODE(backups[0].stat().st_mode),0o750)

    def test_archive_collisions_no_duplicates_and_missing_query_is_skipped(self):
        project=self.base/"project";project.mkdir()
        command(REAL_PYTHON,"-m","venv",project/".venv")
        hook=ROOT/"templates/claude-code/claude/hooks/save-response.sh"
        for text in ["first","second","third","third"]:
            command("bash",hook,env={"CLAUDE_PROJECT_DIR":str(project)},
                    data=json.dumps({"prompt":"question","last_assistant_message":text}))
        files=sorted((project/"responses").glob("*.txt"))
        self.assertEqual(len(files),3)
        self.assertEqual(len({p.read_text() for p in files}),3)
        self.assertTrue(all(stat.S_IMODE(p.stat().st_mode)==0o600 for p in files))
        marker=project/"responses/.last-saved"
        self.assertIn("third",Path(marker.read_text().strip()).read_text())
        result=command("bash",hook,env={"CLAUDE_PROJECT_DIR":str(project)},
                       data=json.dumps({"last_assistant_message":"no query"}))
        # A turn with no user query (for example a slash command) is skipped, not an error.
        self.assertEqual(result.returncode,0)
        self.assertEqual(len(list((project/"responses").glob("*.txt"))),3)

    def test_archive_query_is_the_typed_prompt_not_a_skill_body(self):
        # Claude Code adds the body of an invoked skill to the transcript as a user message
        # with isMeta set. The archive must keep the prompt the user typed in that turn.
        project=self.base/"project";project.mkdir()
        command(REAL_PYTHON,"-m","venv",project/".venv")
        hook=ROOT/"templates/claude-code/claude/hooks/save-response.sh"
        transcript=self.base/"transcript.jsonl"
        rows=[
            {"type":"user","message":{"role":"user","content":"1 yes. 2 yes."}},
            {"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","name":"Skill"}]}},
            {"type":"user","isMeta":True,"sourceToolUseID":"toolu_1","message":{"role":"user","content":[
                {"type":"text","text":"Base directory for this skill: /x/skills/demo\n\n# Demo skill body"}]}},
            {"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"done"}]}},
        ]
        transcript.write_text("".join(json.dumps(row)+"\n" for row in rows))
        command("bash",hook,env={"CLAUDE_PROJECT_DIR":str(project)},
                data=json.dumps({"transcript_path":str(transcript),"last_assistant_message":"done"}))
        saved=Path((project/"responses/.last-saved").read_text().strip()).read_text()
        self.assertEqual(saved,"=== QUERY ===\n1 yes. 2 yes.\n\n=== RESPONSE ===\ndone\n")

    def test_doctor_is_read_only_and_reports_missing_venv(self):
        repo=fixture_repo(self.base/"project")
        shutil.copy(ROOT/"templates/claude-code/project/.gitignore",repo/".gitignore")
        before=snapshot(repo/".git/config")
        result=command("bash",ROOT/"bootstrap.sh","--doctor",cwd=repo,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn("venv interpreter missing",result.stderr)
        self.assertEqual(snapshot(repo/".git/config"),before)
        self.assertFalse((repo/".venv").exists())


    def test_generated_commit_leaves_existing_user_files_untracked(self):
        project=self.base/"sample";project.mkdir()
        (project/"README.md").write_text("user readme\n")
        (project/"notes.txt").write_text("user notes\n")
        command("bash",ROOT/"bootstrap.sh","--agent=none","--no-global","sample",
                cwd=self.base,data="y\nn\ny\n")
        self.assertEqual((project/"README.md").read_text(),"user readme\n")
        tracked=git(project,"ls-files").stdout.splitlines()
        self.assertNotIn("notes.txt",tracked)
        self.assertNotIn("README.md",tracked)
        self.assertNotIn("responses/.gitkeep",tracked)

    def test_existing_native_hooks_and_hookspath_are_preserved(self):
        for kind in ["native","path","custom"]:
            repo=fixture_repo(self.base/kind)
            if kind=="native":
                (repo/".git/hooks/pre-commit").write_text("user hook\n")
            elif kind=="path":
                git(repo,"config","core.hooksPath","custom-hooks")
            else:
                (repo/".githooks").mkdir()
                (repo/".githooks/pre-commit").write_text("user hook\n")
            before=(repo/".git/config").read_bytes()
            result=self.shell('PROJECT_DIR="$1"; configure_git_guards',repo,ok=False)
            self.assertNotEqual(result.returncode,0)
            self.assertEqual((repo/".git/config").read_bytes(),before)

    def test_concurrent_project_lock_refuses_before_mutation(self):
        import fcntl
        project=self.base/"sample"
        lock_dir=Path("/tmp")/f"mkproj-locks-{os.getuid()}"
        lock_dir.mkdir(mode=0o700,exist_ok=True)
        key=hashlib.sha256(str(project).encode()).hexdigest()
        with (lock_dir/key).open("w") as stream:
            fcntl.flock(stream,fcntl.LOCK_EX|fcntl.LOCK_NB)
            result=command("bash",ROOT/"bootstrap.sh","--agent=none","--no-global","sample",
                           cwd=self.base,data="y\nn\ny\n",ok=False)
            self.assertNotEqual(result.returncode,0)
            self.assertIn("Another mkproj instance",result.stderr)
            self.assertFalse(project.exists())

    def test_wrong_project_venv_is_rejected_before_install(self):
        project=self.base/"sample";project.mkdir()
        git(project,"init","-q","-b","main")
        shutil.copy(ROOT/"templates/claude-code/project/.gitignore",project/".gitignore")
        shutil.copy(ROOT/"templates/claude-code/project/.gitattributes",project/".gitattributes")
        for name in ["CLAUDE.md","AGENTS.md"]:(project/name).write_text("fixture")
        (project/".claude").mkdir()
        (project/".claude/settings.json").write_text("{}")
        (project/".venv/bin").mkdir(parents=True)
        (project/".venv/bin/python").symlink_to(REAL_PYTHON)
        result=self.shell('PROJECT_DIR="$1"; phase9_verify',project,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertFalse((project/".env").exists())

    def test_agent_launch_choice_and_missing_agent(self):
        project=self.base/"project";project.mkdir()
        wrapper=self.base/"bin";wrapper.mkdir()
        marker=self.base/"agent"
        (wrapper/"codex").write_text("#!/bin/bash\nprintf '%s' \"$PWD\" > "+str(marker)+"\n")
        (wrapper/"codex").chmod(0o755)
        self.shell('PROJECT_DIR="$1"; PROJECT_NAME=project; MUX=bash; LAUNCH_AGENT=codex; launch_agent',project,
                   env={"PATH":str(wrapper)+":"+os.environ["PATH"]})
        self.assertEqual(marker.read_text(),str(project))
        marker.unlink()
        self.shell('PROJECT_DIR="$1"; LAUNCH_AGENT=none; launch_agent',project)
        self.assertFalse(marker.exists())
        # No global setup runs during agent selection or launch.
        self.assertFalse((project/".claude").exists())



    def test_legacy_auto_venv_upgrades_with_backup(self):
        global_root=self.base/"global";global_root.mkdir()
        bashrc=global_root/".bashrc"
        bashrc.write_text("""# auto-venv cd override
cd() {
    builtin cd "$@"
    if [[ -f ".venv/bin/activate" && -z "${VIRTUAL_ENV:-}" ]]; then
        source .venv/bin/activate
    fi
}
""")
        original=bashrc.read_text()
        self.shell('CONFIGURE_GLOBAL=true; phase7_global "$1"',global_root)
        self.assertIn("MKPROJ_AUTO_VENV",bashrc.read_text())
        backups=list((global_root/"backups").glob(".bashrc.*.bak"))
        self.assertEqual(len(backups),1)
        self.assertEqual(backups[0].read_text(),original)

    def test_auto_venv_switches_only_managed_environments_and_failed_cd_is_safe(self):
        first=self.base/"first";second=self.base/"second";empty=self.base/"empty"
        for path in [first,second,empty]:path.mkdir()
        for path in [first,second]:
            command(REAL_PYTHON,"-m","venv",path/".venv")
        config=self.base/"global";config.mkdir()
        self.shell('CONFIGURE_GLOBAL=true; phase7_global "$1"',config)
        command("bash","-c",
            'set -uo pipefail; source "$1/.bashrc" || exit 11; unset VIRTUAL_ENV MKPROJ_AUTO_VENV; '
            'cd "$2" || exit 12; [[ "${VIRTUAL_ENV:-}" == "$2/.venv" ]] || { printf "Venv path mismatch: actual=%s expected=%s\\n" "${VIRTUAL_ENV:-unset}" "$2/.venv" >&2; exit 13; }; '
            'cd "$3" || exit 14; [[ "${VIRTUAL_ENV:-}" == "$3/.venv" ]] || exit 15; '
            'if cd "$3/nonexistent" 2>/dev/null; then exit 16; fi; '
            '[[ "${VIRTUAL_ENV:-}" == "$3/.venv" ]] || exit 17; '
            'cd "$4" || exit 18; [[ -z "${VIRTUAL_ENV:-}" ]] || exit 19',
            "test",config,first,second,empty,
            env={"VIRTUAL_ENV":None,"MKPROJ_AUTO_VENV":None})

    def test_list_templates_succeeds_with_only_the_default_template(self):
        # A fresh clone ships one template. list_templates must still return 0,
        # or the ERR trap prints a false "failed in phase initialize" on every run.
        templates = self.base/"templates"
        (templates/"claude-code").mkdir(parents=True); (templates/"global").mkdir()
        result = self.shell('TEMPLATES_DIR="$1"; list_templates', templates)
        self.assertEqual(result.stdout, "claude-code\n")

    def test_doctor_detects_tracked_private_paths(self):
        repo=fixture_repo(self.base/"project")
        shutil.copy(ROOT/"templates/claude-code/project/.gitignore",repo/".gitignore")
        (repo/"secrets").mkdir();(repo/"secrets/private.txt").write_text("private")
        git(repo,"add","-f","secrets/private.txt")
        result=self.shell('PROJECT_DIR="$1"; verify_privacy_rules',repo,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn("Private path is already tracked",result.stderr)

    def privacy_fixture(self):
        root = self.base/"projects"
        project = fixture_repo(root/"alpha")
        (project/".mkproj").write_text("{}\n")
        (project/".claude").mkdir()
        (project/".claude/private-identifiers.txt").write_text(
            "# comment\n\n/home/someuser/\nold-handle-xyz\n")
        (project/".claude/private-identifiers.txt.example").write_text("# /home/someuser/\n")
        (project/"notes.txt").write_text("fine\npath is /home/someuser/code\n")
        (project/"untracked.txt").write_text("old-handle-xyz\n")
        git(project, "add", "notes.txt", ".claude/private-identifiers.txt.example")
        git(project, "commit", "-qm", "add notes")
        return root, project

    def test_privacy_scan_reports_hits_redacted_and_exits_2(self):
        root, project = self.privacy_fixture()
        before = snapshot(project/"notes.txt")
        result = command("bash", ROOT/"bootstrap.sh", "scan", "--privacy", root, ok=False)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("notes.txt:2", result.stdout)
        self.assertNotIn("someuser", result.stdout + result.stderr)
        self.assertNotIn("untracked.txt", result.stdout)
        self.assertNotIn("private-identifiers.txt.example:", result.stdout)
        self.assertEqual(snapshot(project/"notes.txt"), before)

    def test_privacy_scan_clean_project_exits_0(self):
        root, project = self.privacy_fixture()
        (project/"notes.txt").write_text("fine\n")
        git(project, "commit", "-qam", "scrub")
        result = command("bash", ROOT/"bootstrap.sh", "scan", "--privacy", root)
        self.assertEqual(result.returncode, 0)
        self.assertIn("clean", result.stdout)

    def test_privacy_scan_skips_project_without_patterns_file(self):
        root, project = self.privacy_fixture()
        (project/".claude/private-identifiers.txt").unlink()
        result = command("bash", ROOT/"bootstrap.sh", "scan", "--privacy", root)
        self.assertEqual(result.returncode, 0)
        self.assertIn("skipped", result.stdout)

    def hook_fixture(self, commands):
        cfg=self.base/"claude-cfg"; cfg.mkdir(exist_ok=True)
        (cfg/"settings.json").write_text(json.dumps({"hooks":{"Stop":[
            {"hooks":[{"type":"command","command":c} for c in commands]}]}}))
        return cfg

    def script(self, name, body):
        path=self.base/name
        path.write_text("#!/bin/bash\n"+body+"\n"); path.chmod(0o755)
        return path

    def test_diagnose_hooks_reports_pass_fail_timeout_and_skips_mutating(self):
        ok=self.script("ok.sh",': "$(cat)"\nexit 0')
        bad=self.script("bad.sh","exit 3")
        slow=self.script("slow.sh","sleep 30")
        victim=self.base/"victim.txt"; victim.write_text("keep")
        cfg=self.hook_fixture([str(ok),str(bad),str(slow),f"rm {victim}"])
        conf=self.base/"conf"; conf.write_text("DIAGNOSE_HOOK_TIMEOUT=1\n")
        result=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",cfg/"settings.json",
                       env={"MKPROJ_CONFIG":str(conf)},ok=False)
        self.assertEqual(result.returncode,2)
        rows={l.split()[-1]:l for l in result.stdout.splitlines() if "script:" in l or "cmd:" in l}
        self.assertIn("PASS",rows[str(ok)]); self.assertIn("FAIL(3)",rows[str(bad)])
        self.assertIn("TIMEOUT",rows[str(slow)]); self.assertIn("SKIPPED",rows[f"{victim}"])
        self.assertIn("script:slow.sh",rows[str(slow)])
        self.assertEqual(victim.read_text(),"keep")
        self.assertIn("4 hook(s) examined",result.stdout)

    def test_public_file_set_excludes_dev_files_and_installs(self):
        result=command("bash",ROOT/"scripts/publish-public.sh","--dry-run")
        files=[l.strip() for l in result.stdout.splitlines() if l.startswith("  ")]
        self.assertIn("bootstrap.sh",files); self.assertIn("install.sh",files)
        for f in files:
            for private in ("CLAUDE.md","AGENTS.md","tasks/","tests/","responses/","scripts/",".claude/","release.sh","RELEASING.md"):
                self.assertFalse(f.startswith(private) or f==private,f)

    def test_diagnose_hooks_uses_each_hooks_own_timeout(self):
        slow=self.script("slow2.sh","sleep 2")
        cfg=self.base/"claude-cfg"; cfg.mkdir(exist_ok=True)
        (cfg/"settings.json").write_text(json.dumps({"hooks":{"Stop":[{"hooks":[
            {"type":"command","command":str(slow),"timeout":10}]}]}}))
        conf=self.base/"conf"; conf.write_text("DIAGNOSE_HOOK_TIMEOUT=1\n")
        result=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",cfg/"settings.json",
                       env={"MKPROJ_CONFIG":str(conf)})
        self.assertEqual(result.returncode,0)
        self.assertIn("PASS",result.stdout)

    def test_diagnose_hooks_all_pass_exits_zero_and_uses_config_dir(self):
        ok=self.script("ok.sh",': "$(cat)"\nexit 0')
        cfg=self.hook_fixture([str(ok)])
        result=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",
                       env={"CLAUDE_CONFIG_DIR":str(cfg),"MKPROJ_CONFIG":str(self.base/"none")})
        self.assertEqual(result.returncode,0)
        self.assertIn("PASS",result.stdout)
        # A bare settings path also selects hook mode.
        again=command("bash",ROOT/"bootstrap.sh","diagnose",cfg/"settings.json",
                      env={"MKPROJ_CONFIG":str(self.base/"none")})
        self.assertIn("1 hook(s) examined",again.stdout)

    def test_diagnose_hooks_receives_json_payload_and_attributes_plugin(self):
        sink=self.base/"stdin.json"
        hook=self.script("payload.sh",f'cat > {sink}')
        plugin=self.base/"plugins"/"cache"/"demo-plugin"; plugin.mkdir(parents=True)
        shutil.copy(hook,plugin/"run.sh")
        cfg=self.hook_fixture([str(plugin/"run.sh")])
        result=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",cfg/"settings.json",
                       env={"MKPROJ_CONFIG":str(self.base/"none")})
        self.assertIn("plugin:demo-plugin",result.stdout)
        self.assertTrue(sink.exists())
        self.assertEqual(json.loads(sink.read_text())["hook_event_name"],"Stop")

    def test_diagnose_hooks_rejects_missing_or_invalid_settings(self):
        missing=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",self.base/"nope.json",ok=False)
        self.assertEqual(missing.returncode,1)
        (self.base/"bad.json").write_text("{not json")
        invalid=command("bash",ROOT/"bootstrap.sh","diagnose","--hooks",self.base/"bad.json",ok=False)
        self.assertEqual(invalid.returncode,1)
        self.assertIn("not valid JSON",invalid.stderr)

    def timeouts(self, conf_text):
        conf=self.base/"conf"
        if conf_text is not None: conf.write_text(conf_text)
        out=self.shell('MKPROJ_CONFIG="$1"; generate_settings_json',conf).stdout
        hooks=json.loads(out)["hooks"]
        return {Path(h["command"]).name:h["timeout"] for evt in hooks.values() for g in evt for h in g["hooks"]}

    def test_default_hook_timeouts_match_previous_hardcoded_values(self):
        got=self.timeouts(None)
        self.assertEqual(got,{"protect-files.sh":10,"warn-large-files.sh":10,"scan-secrets.sh":10,
            "block-dangerous-commands.sh":10,"auto-test.sh":30,"format-on-save.sh":10,
            "session-start.sh":10,"notify.sh":10,"save-response.sh":30,"auto-commit.sh":30})

    def test_config_overrides_timeouts_and_bad_values_fall_back(self):
        got=self.timeouts("HOOK_TIMEOUT_GUARD=25\nHOOK_TIMEOUT_AUTO_COMMIT=99\nHOOK_TIMEOUT_NOTIFY=0\n"
                          "HOOK_TIMEOUT_FORMAT=$(touch pwned)\nBOGUS=1\n")
        self.assertEqual(got["protect-files.sh"],25); self.assertEqual(got["block-dangerous-commands.sh"],25)
        self.assertEqual(got["auto-commit.sh"],99)
        self.assertEqual(got["notify.sh"],10); self.assertEqual(got["format-on-save.sh"],10)
        self.assertFalse((ROOT/"pwned").exists()); self.assertFalse(Path("pwned").exists())

    def test_global_skill_hook_timeout_uses_config(self):
        home=self.base/"home"; (home/".claude").mkdir(parents=True)
        (home/".claude/settings.json").write_text('{"hooks":{"PostToolUse":[]}}')
        conf=self.base/"conf"; conf.write_text("HOOK_TIMEOUT_GLOBAL_SKILL_IMPORT=42\n")
        self.shell('MKPROJ_CONFIG="$2"; TEST_MODE=false; CONFIGURE_GLOBAL=true; phase7_global "$1"',home,conf)
        timeout=json.loads((home/".claude/settings.json").read_text())["hooks"]["PostToolUse"][0]["hooks"][0]["timeout"]
        self.assertEqual(timeout,42)

    # ---- reap -------------------------------------------------------------
    def reap_fixture(self, days_old=100):
        from datetime import datetime, timedelta, timezone
        repo=fixture_repo(self.base/"reapme")
        (repo/"docs").mkdir()
        files={"docs/unused.md":"unused\n","docs/used.md":"used\n","docs/edited.md":"orig\n"}
        for rel,text in files.items(): (repo/rel).write_text(text)
        (repo/"README.md").write_text("see used.md for details\n")
        (repo/".claude").mkdir();(repo/".claude/infra.sh").write_text("#!/bin/sh\n")
        git(repo,"add","-A");git(repo,"commit","-qm","files")
        (repo/"docs/edited.md").write_text("changed by user\n")
        sha=lambda t: hashlib.sha256(t.encode()).hexdigest()
        entry=lambda text,tier: {"template_hash":sha(text),"installed_hash":sha(text),"status":"installed","tier":tier}
        stamp=(datetime.now(timezone.utc)-timedelta(days=days_old)).strftime("%Y-%m-%dT%H:%M:%SZ")
        (repo/".mkproj").write_text(json.dumps({"format":1,"mkproj_version":"3.2.3","installed_at":stamp,"updated_at":stamp,
            "components":[],"files":{"docs/unused.md":entry("unused\n","optional"),"docs/used.md":entry("used\n","optional"),
            "docs/edited.md":entry("orig\n","optional"),".claude/infra.sh":entry("#!/bin/sh\n","infrastructure")}}))
        return repo

    def run_reap(self, repo, *args, **kwargs):
        logs=self.base/"changelog"
        return command("bash",ROOT/"bootstrap.sh","reap",repo,*args,env={"MKPROJ_CHANGELOG_DIR":str(logs)},**kwargs),logs

    def test_reap_dry_run_changes_nothing(self):
        repo=self.reap_fixture()
        result,logs=self.run_reap(repo)
        self.assertRegex(result.stdout,r"docs/unused\.md\s+REAP")
        self.assertRegex(result.stdout,r"docs/used\.md\s+keep \(referenced\)")
        self.assertRegex(result.stdout,r"docs/edited\.md\s+keep \(edited since install\)")
        self.assertNotIn("infra.sh",result.stdout)
        self.assertTrue((repo/"docs/unused.md").exists())
        self.assertFalse(logs.exists())
        self.assertFalse((repo/"backups").exists())

    def test_reap_respects_age_threshold(self):
        repo=self.reap_fixture(days_old=10)
        result,_=self.run_reap(repo,"--apply")
        self.assertIn("too young",result.stdout+result.stderr)
        self.assertTrue((repo/"docs/unused.md").exists())
        result,logs=self.run_reap(repo,"--apply","--min-age-days","5")
        self.assertFalse((repo/"docs/unused.md").exists())

    def test_reap_apply_backs_up_logs_then_deletes(self):
        repo=self.reap_fixture()
        result,logs=self.run_reap(repo,"--apply")
        self.assertFalse((repo/"docs/unused.md").exists())
        for rel in ("docs/used.md","docs/edited.md",".claude/infra.sh"):
            self.assertTrue((repo/rel).exists(),rel)
        backups=list((repo/"backups").glob("reap-*/docs/unused.md"))
        self.assertEqual(len(backups),1)
        self.assertEqual(backups[0].read_text(),"unused\n")
        text=(logs/"migration-changelog-reapme.txt").read_text()
        self.assertRegex(text,rf"\[\d{{4}}-\d\d-\d\dT[\d:]+Z\] ACTION: DELETED {repo}/docs/unused\.md -> -\nREASON: [^\n]+\n")
        self.assertNotIn("—",text)

    def test_reap_keeps_file_when_changelog_cannot_be_written(self):
        repo=self.reap_fixture()
        blocker=self.base/"notadir"; blocker.write_text("x")
        result=command("bash",ROOT/"bootstrap.sh","reap",repo,"--apply",env={"MKPROJ_CHANGELOG_DIR":str(blocker/"sub")},ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertTrue((repo/"docs/unused.md").exists())

    # ---- rename-prefix ----------------------------------------------------
    def rename_fixture(self):
        root=(self.base/"projs").resolve(); root.mkdir()
        repos=self.base/"repos"; repos.mkdir()
        def make(name, files, bare=False):
            repo=fixture_repo(root/name)
            (repo/".gitignore").write_text(".venv/\nbackups/\n.mkproj\nresponses/\n")
            for rel,text in files.items():
                (repo/rel).parent.mkdir(parents=True,exist_ok=True); (repo/rel).write_text(text)
            git(repo,"add","-A");git(repo,"commit","-qm","setup")
            if bare:
                command(REAL_GIT,"init","-q","--bare",repos/f"{name}.git")
                git(repo,"remote","add","origin",repos/f"{name}.git")
            return repo
        alpha=make("alpha",{"CLAUDE.md":"mine\n",".claude/settings.json":f'{{"hooks":"{root}/alpha/.claude/hooks/x.sh","other":"{root}/alpha-two/y"}}\n'},bare=True)
        (alpha/".venv/bin").mkdir(parents=True)
        (alpha/".venv/pyvenv.cfg").write_text(f"home = /usr/bin\ncommand = /usr/bin/python3 -m venv {root}/alpha/.venv\n")
        (alpha/".venv/bin/tool").write_text(f"#!{root}/alpha/.venv/bin/python\nprint(1)\n")
        (alpha/".venv/bin/other").write_text(f"#!{root}/alpha-two/.venv/bin/python\n")
        (alpha/".mkproj").write_text(json.dumps({"format":1,"project_dir":f"{root}/alpha","files":{}}))
        make("beta",{"AGENTS.md":"codex rules\n"})
        make("gamma",{"README.md":"plain\n"})
        make("cc-delta",{"CLAUDE.md":"ok\n"})
        make("auto-brain",{"CLAUDE.md":"hands off\n"})
        dirty=make("dirty",{"CLAUDE.md":"d\n"}); (dirty/"scratch.txt").write_text("untracked")
        make("locked",{"CLAUDE.md":"l\n"})
        return root,repos

    def run_rename(self, root, repos, *args, data=None, ok=True):
        return command("bash",ROOT/"bootstrap.sh","rename-prefix",root,*args,
            env={"MKPROJ_REPOSITORIES_DIR":str(repos),"MKPROJ_CHANGELOG_DIR":str(self.base/"changelog")},data=data,ok=ok)

    def test_rename_prefix_dry_run_lists_and_changes_nothing(self):
        root,repos=self.rename_fixture()
        before=sorted(p.name for p in root.iterdir())
        result=self.run_rename(root,repos)
        self.assertEqual(sorted(p.name for p in root.iterdir()),before)
        out=result.stdout
        self.assertIn("RENAME    alpha -> cc-alpha",out)
        self.assertIn("RENAME    beta -> cx-beta",out)
        self.assertIn("bare repo:",out)
        self.assertIn("edit path in: .venv/pyvenv.cfg",out)
        self.assertIn("edit path in: .venv/bin/tool",out)
        self.assertNotIn(".venv/bin/other",out)
        self.assertIn("edit path in: .claude/settings.json",out)
        self.assertIn("BLOCKED: git tree is dirty",out)
        self.assertIn("EXCLUDED  auto-brain",out)
        self.assertRegex(out,r"OK\s+gamma")
        self.assertRegex(out,r"OK\s+cc-delta")
        self.assertFalse((self.base/"changelog").exists())

    def test_rename_prefix_exclude_option(self):
        root,repos=self.rename_fixture()
        result=self.run_rename(root,repos,"--exclude","beta")
        self.assertIn("EXCLUDED  beta",result.stdout)
        self.assertNotIn("cx-beta",result.stdout)

    def test_rename_prefix_blocks_running_lock(self):
        import fcntl
        root,repos=self.rename_fixture()
        lock_dir=Path("/tmp")/f"mkproj-locks-{os.getuid()}"
        lock_dir.mkdir(mode=0o700,exist_ok=True)
        key=hashlib.sha256(str(root/"locked").encode()).hexdigest()
        with (lock_dir/key).open("w") as stream:
            fcntl.flock(stream,fcntl.LOCK_EX|fcntl.LOCK_NB)
            result=self.run_rename(root,repos,"--apply",data="y\ny\ny\ny\n")
        self.assertIn("a mkproj lock is held",result.stdout)
        self.assertTrue((root/"locked").exists())
        self.assertFalse((root/"cc-locked").exists())
        (lock_dir/key).unlink()

    def test_rename_prefix_apply_declines_on_closed_stdin(self):
        root,repos=self.rename_fixture()
        before=sorted(p.name for p in root.iterdir())
        self.run_rename(root,repos,"--apply",data="")
        self.assertEqual(sorted(p.name for p in root.iterdir()),before)
        self.assertFalse((self.base/"changelog").exists())

    def test_rename_prefix_apply_confirms_each_rename_and_fixes_paths(self):
        root,repos=self.rename_fixture()
        result=self.run_rename(root,repos,"--apply",data="y\nn\n")
        self.assertTrue((root/"cc-alpha").is_dir()); self.assertFalse((root/"alpha").exists())
        self.assertTrue((root/"beta").is_dir()); self.assertFalse((root/"cx-beta").exists())
        for name in ("dirty","locked","auto-brain","gamma"):
            self.assertTrue((root/name).is_dir(),name)
        new=root/"cc-alpha"
        self.assertIn(f"{root}/cc-alpha/.venv/bin/python",(new/".venv/bin/tool").read_text())
        self.assertIn(f"{root}/alpha-two/.venv",(new/".venv/bin/other").read_text())
        self.assertIn(f"venv {root}/cc-alpha/.venv",(new/".venv/pyvenv.cfg").read_text())
        settings=json.loads((new/".claude/settings.json").read_text())
        self.assertEqual(settings["hooks"],f"{root}/cc-alpha/.claude/hooks/x.sh")
        self.assertEqual(settings["other"],f"{root}/alpha-two/y")
        self.assertEqual(json.loads((new/".mkproj").read_text())["project_dir"],f"{root}/cc-alpha")
        self.assertTrue((repos/"cc-alpha.git").is_dir()); self.assertFalse((repos/"alpha.git").exists())
        self.assertEqual(git(new,"remote","get-url","origin").stdout.strip(),str(repos/"cc-alpha.git"))
        backups=list((new/"backups").glob("rename-*/.venv/bin/tool"))
        self.assertEqual(len(backups),1)
        self.assertIn(f"{root}/alpha/.venv/bin/python",backups[0].read_text())
        text=(self.base/"changelog/migration-changelog-alpha.txt").read_text()
        self.assertRegex(text,rf"ACTION: RENAMED {root}/alpha -> {root}/cc-alpha\nREASON: ")
        self.assertLess(text.index("RENAMED"),text.index("MODIFIED"))
        self.assertFalse((self.base/"changelog/migration-changelog-beta.txt").exists())

    def test_rename_prefix_agent_detection_and_names(self):
        work=self.base/"detect"; work.mkdir()
        for name,files in {"both-default":("CLAUDE.md","AGENTS.md"),"claude-real":("CLAUDE.md","AGENTS.md"),
                           "codex-real":("CLAUDE.md","AGENTS.md"),"stored":("CLAUDE.md",)}.items():
            (work/name).mkdir()
            for f in files:
                shutil.copy(ROOT/"templates/claude-code/project"/f,work/name/f)
        (work/"claude-real/CLAUDE.md").write_text("custom\n")
        (work/"codex-real/AGENTS.md").write_text("custom\n")
        (work/"stored/.mkproj").write_text('{"agent":"codex"}')
        result=self.shell('for d in both-default claude-real codex-real stored; do printf "%s=%s\\n" $d "$(_rn_detect_agent "$1/$d")"; done; '
                          'printf "%s %s %s %s\\n" "$(_rn_target_name foo claude)" "$(_rn_target_name cc-foo codex)" "$(_rn_target_name cx-foo claude)" "$(_rn_target_name foo none)"',work)
        self.assertEqual(result.stdout.split("\n")[:5],["both-default=ambiguous","claude-real=claude","codex-real=codex","stored=codex","cc-foo cx-foo cc-foo foo"])


def crc32_hex(data):
    import zlib
    if isinstance(data, str):
        data = data.encode()
    return format(zlib.crc32(data) & 0xFFFFFFFF, "08x")


class AgentDefaultsDedupeTests(unittest.TestCase):
    """TODO-C (old-default overwrite), TODO-D (agent gating), TODO-B (dedupe-md)."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-agent-")
        self.base = Path(self.temp.name)
        self.logs = self.base/"logs"
        self.env = {"MKPROJ_MIGRATION_LOG_DIR": str(self.logs)}

    def tearDown(self):
        self.temp.cleanup()

    def shell(self, text, *args, **kwargs):
        env = {**self.env, **kwargs.pop("env", {})}
        return command("bash", "-c", 'set -euo pipefail; source "$1/bootstrap.sh"; TEMPLATE_DIR="$1/templates/claude-code"; shift; '+text,
                       "test", ROOT, *args, env=env, **kwargs)

    def mkproj(self, *args, **kwargs):
        env = {**self.env, **kwargs.pop("env", {})}
        return command("bash", ROOT/"bootstrap.sh", *args, env=env, **kwargs)

    def project(self, name="sample", agent=None, claude=None, agents=None):
        path = self.base/"work"/name
        path.mkdir(parents=True)
        tpl = ROOT/"templates/claude-code/project"
        for fname, content in (("CLAUDE.md", claude), ("AGENTS.md", agents)):
            if content is None:
                continue
            (path/fname).write_text((tpl/fname).read_text() if content == "default" else content)
        self.shell('registry_create "$1" "$MKPROJ_VERSION" "[]" "${2:-}"', path, agent or "")
        return path

    def table(self, rel, content):
        table = self.base/"crcs.json"
        table.write_text(json.dumps({"format": 1, "templates": {"claude-code": {"0.0.1": {rel: crc32_hex(content)}}}}))
        return {"DEFAULT_CRCS_FILE": str(table)}

    # ---- TODO-C: historical default CRCs -------------------------------------------------

    def test_version_shows_short_hash_in_a_clone(self):
        version = re.search(r'^MKPROJ_VERSION="([^"]+)"', (ROOT/"bootstrap.sh").read_text(), re.M).group(1)
        head = git(ROOT, "rev-parse", "--short=7", "HEAD").stdout.strip()
        out = command("bash", ROOT/"bootstrap.sh", "--version").stdout.strip()
        self.assertEqual(out, f"mkproj {version}+{head}")

    def test_crc32_matches_zlib_and_shipped_table_is_current(self):
        sample = ROOT/"templates/claude-code/project/CLAUDE.md"
        result = self.shell('crc32_file "$1"', sample)
        self.assertEqual(result.stdout.strip(), crc32_hex(sample.read_bytes()))
        table = json.loads((ROOT/"templates/.default-crcs.json").read_text())["templates"]["claude-code"]
        self.assertIn("3.0.0", table)
        version = command("bash", ROOT/"bootstrap.sh", "--version").stdout.split()[1].split("+")[0]
        self.assertIn(version, table)
        for rel, tpl in (("CLAUDE.md", "project/CLAUDE.md"), (".claude/hooks/notify.sh", "claude/hooks/notify.sh"),
                         (".githooks/pre-commit", "git-hooks/pre-commit")):
            self.assertEqual(table[version][rel], crc32_hex((ROOT/"templates/claude-code"/tpl).read_bytes()))

    def test_record_script_is_idempotent_and_reads_tags(self):
        out = self.base/"table.json"
        env = {"DEFAULT_CRCS_FILE": str(out)}
        command("bash", ROOT/"scripts/record-default-crcs.sh", env=env)
        first = out.read_text()
        command("bash", ROOT/"scripts/record-default-crcs.sh", env=env)
        self.assertEqual(out.read_text(), first)
        if git(ROOT, "tag", "--list", "v3.0.0").stdout.strip():
            command("bash", ROOT/"scripts/record-default-crcs.sh", "--tag", "v3.0.0", env=env)
            table = json.loads(out.read_text())["templates"]["claude-code"]
            self.assertIn("3.0.0", table)
            old = git(ROOT, "show", "v3.0.0:templates/claude-code/claude/hooks/protect-files.sh").stdout
            self.assertEqual(table["3.0.0"][".claude/hooks/protect-files.sh"], crc32_hex(old))
        result = command("bash", ROOT/"scripts/record-default-crcs.sh", "--tag", "v9.9.9", env=env, ok=False)
        self.assertNotEqual(result.returncode, 0)

    def test_old_default_is_overwritten_but_user_edits_and_current_are_kept(self):
        env = self.table("docs/install.md", "old install\n")
        project = self.project(agent="claude", claude="default")
        current = (ROOT/"templates/claude-code/project/docs/install.md").read_text()
        (project/"docs").mkdir()
        target = project/"docs/install.md"
        decide = 'file_update_decision "$1" docs/install.md'
        target.write_text("old install\n")
        self.assertEqual(self.shell(decide, project, env=env).stdout.strip(), "overwrite_default")
        target.write_text("old install\nmy notes\n")
        self.assertNotEqual(self.shell(decide, project, env=env).stdout.strip(), "overwrite_default")
        target.write_text(current)
        self.assertNotEqual(self.shell(decide, project, env=env).stdout.strip(), "overwrite_default")

    def test_old_default_with_project_name_placeholder_matches_rendered_file(self):
        env = self.table("README.md", "# {{PROJECT_NAME}}\nold text\n")
        project = self.project(name="sample", agent="claude", claude="default")
        probe = 'if file_matches_old_default "$1" README.md; then echo yes; else echo no; fi'
        (project/"README.md").write_text("# sample\nold text\n")
        self.assertEqual(self.shell(probe, project, env=env).stdout.strip(), "yes")
        (project/"README.md").write_text("# sample\nold text edited\n")
        self.assertEqual(self.shell(probe, project, env=env).stdout.strip(), "no")

    def test_scan_overwrites_old_default_silently_and_skips_symlinks(self):
        env = self.table("docs/install.md", "old install\n")
        project = self.project(agent="claude", claude="default")
        (project/"docs").mkdir()
        (project/"docs/install.md").write_text("old install\n")
        (project/"docs/running.md").symlink_to(self.base/"elsewhere.md")
        self.mkproj("scan", project, "--yes", env=env)
        current = (ROOT/"templates/claude-code/project/docs/install.md").read_text()
        self.assertEqual((project/"docs/install.md").read_text(), current)
        self.assertTrue((project/"docs/running.md").is_symlink())

    # ---- TODO-D: agent choice gates installs ----------------------------------------------

    def install_into(self, agent):
        project = self.base/f"install-{agent}"
        project.mkdir()
        self.shell('PROJECT_DIR="$1"; PROJECT_NAME=sample; MODULE_NAME=sample; LAUNCH_AGENT="$2"; '
                   'phase5_claude_config; install_project_tree; write_registry_initial', project, agent)
        return project

    def test_install_is_gated_by_agent(self):
        claude = self.install_into("claude")
        self.assertTrue((claude/"CLAUDE.md").is_file())
        self.assertFalse((claude/"AGENTS.md").exists())
        self.assertTrue((claude/".claude/settings.json").is_file())
        self.assertTrue((claude/".claude/hooks/notify.sh").is_file())
        codex = self.install_into("codex")
        self.assertTrue((codex/"AGENTS.md").is_file())
        for gone in ("CLAUDE.md", ".claude/settings.json", ".claude/hooks", ".claude/rules", ".claude/protected-branches"):
            self.assertFalse((codex/gone).exists(), gone)
        self.assertTrue((codex/"README.md").is_file())
        none = self.install_into("none")
        for kept in ("CLAUDE.md", "AGENTS.md", ".claude/settings.json", ".claude/rules/security.md"):
            self.assertTrue((none/kept).exists(), kept)
        for project, agent in ((claude, "claude"), (codex, "codex"), (none, "none")):
            registry = json.loads((project/".mkproj").read_text())
            self.assertEqual(registry["agent"], agent)
        self.assertNotIn("AGENTS.md", json.loads((claude/".mkproj").read_text())["files"])
        self.assertNotIn("CLAUDE.md", json.loads((codex/".mkproj").read_text())["files"])

    def test_full_setup_with_codex_persists_agent_and_skips_claude_files(self):
        stubs = self.base/"bin"; stubs.mkdir()
        (stubs/"codex").write_text("#!/bin/bash\nexit 0\n"); (stubs/"codex").chmod(0o755)
        work = self.base/"setup"; work.mkdir()
        self.mkproj("--agent=codex", "--no-global", "sample", cwd=work, data="y\nn\ny\n",
                    env={"PATH": str(stubs)+":"+os.environ["PATH"]})
        project = work/"sample"
        self.assertEqual(json.loads((project/".mkproj").read_text())["agent"], "codex")
        self.assertTrue((project/"AGENTS.md").is_file())
        self.assertFalse((project/"CLAUDE.md").exists())
        self.assertFalse((project/".claude/settings.json").exists())

    def test_scan_with_unset_agent_fails_clearly_without_touching_files(self):
        env = self.table("docs/install.md", "old install\n")
        project = self.project(claude="default", agents="default")
        (project/"docs").mkdir()
        (project/"docs/install.md").write_text("old install\n")
        result = self.mkproj("scan", project, "--yes", env=env, ok=False, data="")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Agent is not set", result.stderr)
        self.assertEqual((project/"docs/install.md").read_text(), "old install\n")
        self.assertNotIn("agent", json.loads((project/".mkproj").read_text()))

    def test_scan_with_agent_flag_persists_and_ignores_the_other_directive_file(self):
        project = self.project(claude="default", agents="# vestigial\n")
        self.mkproj("scan", project, "--yes", "--agent=claude")
        self.assertEqual(json.loads((project/".mkproj").read_text())["agent"], "claude")
        self.assertEqual((project/"AGENTS.md").read_text(), "# vestigial\n")
        self.assertTrue((project/".claude/settings.json").is_file())
        self.mkproj("scan", project, "--yes")  # now runs from the persisted value
        codex = self.project(name="cx", claude="default", agents="default")
        self.mkproj("scan", codex, "--yes", "--agent=codex")
        self.assertFalse((codex/".claude/settings.json").exists())
        self.assertTrue((codex/"CLAUDE.md").is_file())

    def test_adopt_requires_agent_when_not_interactive(self):
        project = self.base/"legacy"; project.mkdir()
        (project/"CLAUDE.md").write_text("# mine\n")
        result = self.mkproj("adopt", project, ok=False, data="")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Agent is not set", result.stderr)
        self.assertFalse((project/".mkproj").exists())
        self.mkproj("adopt", project, "--agent=claude")
        self.assertEqual(json.loads((project/".mkproj").read_text())["agent"], "claude")

    # ---- TODO-B: dedupe-md --------------------------------------------------------------

    def test_dedupe_dry_run_is_default_and_writes_nothing(self):
        project = self.project(agent="claude", claude="# custom\n", agents="default")
        before = {p.name: p.read_bytes() for p in project.iterdir() if p.is_file()}
        result = self.mkproj("dedupe-md", project)
        self.assertIn("REMOVABLE AGENTS.md", result.stdout)
        self.assertEqual({p.name: p.read_bytes() for p in project.iterdir() if p.is_file()}, before)
        self.assertFalse(self.logs.exists())
        self.assertFalse((project/"backups").exists())

    def test_dedupe_decision_table(self):
        cases = [
            ("both-custom", None, "# a\n", "# b\n", "keep both"),
            ("claude-custom", None, "# a\n", "default", "REMOVABLE AGENTS.md"),
            ("agents-custom", None, "default", "# b\n", "REMOVABLE CLAUDE.md"),
            ("both-default-claude", "claude", "default", "default", "REMOVABLE AGENTS.md"),
            ("both-default-codex", "codex", "default", "default", "REMOVABLE CLAUDE.md"),
            ("both-default-unset", None, "default", "default", "undecided"),
            ("both-default-none", "none", "default", "default", "undecided"),
            ("conflict", "codex", "# a\n", "default", "conflict"),
        ]
        for name, agent, claude, agents, expect in cases:
            with self.subTest(name):
                project = self.project(name=name, agent=agent, claude=claude, agents=agents)
                self.assertIn(expect, self.mkproj("dedupe-md", project).stdout)

    def test_dedupe_old_default_counts_as_default(self):
        env = self.table("AGENTS.md", "old agents file\n")
        project = self.project(claude="# a\n", agents="old agents file\n")
        self.assertIn("REMOVABLE AGENTS.md", self.mkproj("dedupe-md", project, env=env).stdout)

    def test_dedupe_never_touches_symlinks_or_single_files(self):
        project = self.project(name="linked", claude="# a\n")
        (project/"AGENTS.md").symlink_to("CLAUDE.md")
        result = self.mkproj("dedupe-md", project, "--apply")
        self.assertIn("symlink", result.stdout)
        self.assertTrue((project/"AGENTS.md").is_symlink())
        self.assertTrue((project/"CLAUDE.md").is_file())
        single = self.project(name="single", claude="# a\n")
        self.assertIn("nothing to do", self.mkproj("dedupe-md", single, "--apply").stdout)

    def test_dedupe_apply_logs_first_backs_up_and_deletes(self):
        import re
        project = self.project(name="victim", claude="# custom\n", agents="default")
        agents_text = (project/"AGENTS.md").read_text()
        self.mkproj("dedupe-md", project, "--apply")
        self.assertFalse((project/"AGENTS.md").exists())
        self.assertEqual((project/"CLAUDE.md").read_text(), "# custom\n")
        backups = list((project/"backups").glob("AGENTS.md.*.dedupe-md.bak"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), agents_text)
        text = (self.logs/"migration-changelog-victim.txt").read_text()
        self.assertRegex(text, r"\[\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\] ACTION: DELETED "
                         + re.escape(str(project/"AGENTS.md")) + r" -> -\nREASON: [^\n]+\n")
        registry = json.loads((project/".mkproj").read_text())
        self.assertNotIn("AGENTS.md", registry["files"])
        self.assertEqual(registry["agent"], "claude")
        self.assertIn("ACTION: MODIFIED", text)
        # A later scan must not reinstall the removed file.
        self.mkproj("scan", project, "--yes")
        self.assertFalse((project/"AGENTS.md").exists())

    def test_dedupe_apply_deletes_nothing_when_backup_fails(self):
        project = self.project(name="nobackup", claude="# custom\n", agents="default")
        (project/"backups").write_text("a file, so the backup directory cannot be created")
        result = self.mkproj("dedupe-md", project, "--apply", ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((project/"AGENTS.md").is_file())
        text = (self.logs/"migration-changelog-nobackup.txt").read_text()
        self.assertLess(text.index("ACTION: DELETED"), text.index("FAILED: DELETED"))

    def test_dedupe_works_without_a_registry(self):
        project = self.base/"bare"; project.mkdir()
        (project/"CLAUDE.md").write_text("# custom\n")
        shutil.copy(ROOT/"templates/claude-code/project/AGENTS.md", project/"AGENTS.md")
        self.mkproj("dedupe-md", project, "--apply")
        self.assertFalse((project/"AGENTS.md").exists())
        self.assertFalse((project/".mkproj").exists())


class AuditTests(unittest.TestCase):
    """Fleet audit: one walker, gates, ledger. Report only: nothing in the tree may change."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-audit-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.state = self.base/"state"
        self.root = self.base/"fleet"; self.root.mkdir()

    def repo(self, name, files=None, committed=True):
        path = fixture_repo(self.root/name)
        for rel, text in (files or {}).items():
            (path/rel).write_text(text)
        if files and committed:
            git(path, "add", "-A"); git(path, "commit", "-qm", "setup")
        return path

    def audit(self, *args, ok=True, target=None):
        return command("bash", ROOT/"bootstrap.sh", "audit", target or self.root, *args,
                       env={"MKPROJ_STATE_DIR": str(self.state)}, ok=ok)

    def lines(self, result):
        return [line.split("\t") for line in result.stdout.splitlines() if "\t" in line]

    def test_reports_findings_blocks_and_changes_nothing(self):
        self.repo("alpha", {"CLAUDE.md": "mine\n"})
        self.repo("beta", {"AGENTS.md": "codex\n"})
        self.repo("gamma", {"notes.txt": "plain\n"})
        self.repo("Delta", {"CLAUDE.md": "caps\n"})
        self.repo("dirty", {"CLAUDE.md": "d\n"}, committed=False)
        before = {p.name: snapshot(p/"CLAUDE.md") for p in self.root.iterdir() if (p/"CLAUDE.md").exists()}
        result = self.audit("--porcelain", ok=False)
        self.assertEqual(result.returncode, 2)
        rows = {tuple(r[:2]): r[2] for r in self.lines(result)}
        self.assertIn(("UNMANAGED", "alpha"), rows)
        self.assertEqual(rows[("RENAME", "alpha")], "alpha -> cc-alpha")
        self.assertEqual(rows[("RENAME", "beta")], "beta -> cx-beta")
        self.assertIn("not a valid mkproj name", rows[("RENAME", "Delta")])
        self.assertEqual(rows[("BLOCKED", "dirty")], "uncommitted changes")
        self.assertNotIn(("RENAME", "gamma"), rows)
        self.assertNotIn(("BLOCKED", "alpha"), rows)
        self.assertEqual({p.name: snapshot(p/"CLAUDE.md") for p in self.root.iterdir() if (p/"CLAUDE.md").exists()}, before)
        self.assertFalse(self.state.exists())
        self.assertFalse(any((p/".mkproj").exists() for p in self.root.iterdir()))

    def test_clean_quiet_run_prints_nothing_and_exits_zero(self):
        self.repo("gamma", {"notes.txt": "plain\n"})
        managed = self.repo("cc-ok", {"CLAUDE.md": "ok\n"})
        version = re.search(r'^MKPROJ_VERSION="([^"]+)"', (ROOT/"bootstrap.sh").read_text(), re.M).group(1)
        (managed/".mkproj").write_text(json.dumps({"format": 1, "mkproj_version": version, "files": {}, "agent": "claude"}))
        result = self.audit("--quiet")
        self.assertEqual((result.returncode, result.stdout), (0, ""))

    def test_quiet_prints_finding_lines_only(self):
        self.repo("alpha", {"CLAUDE.md": "mine\n"})
        self.repo("dirty", {"CLAUDE.md": "d\n"}, committed=False)
        out = self.audit("--quiet", ok=False).stdout
        self.assertIn("RENAME", out)
        self.assertNotIn("BLOCKED", out)
        self.assertNotIn("projects=", out)

    def test_a_project_folder_can_be_audited_directly(self):
        self.repo("alpha", {"CLAUDE.md": "mine\n"})
        result = self.audit("--porcelain", ok=False, target=self.root/"alpha")
        self.assertEqual({r[1] for r in self.lines(result)}, {"alpha"})

    def test_dot_target_reports_the_real_folder_name(self):
        project = self.repo("alpha", {"CLAUDE.md": "mine\n"})
        result = command("bash", ROOT/"bootstrap.sh", "audit", ".", "--porcelain", cwd=project,
                         env={"MKPROJ_STATE_DIR": str(self.state)}, ok=False)
        rows = {tuple(r[:2]): r[2] for r in self.lines(result)}
        self.assertEqual(rows[("RENAME", "alpha")], "alpha -> cc-alpha")

    def test_help_after_a_command_word_prints_usage(self):
        for flag in ("--help", "-h"):
            result = command("bash", ROOT/"bootstrap.sh", "audit", flag)
            self.assertIn("mkproj audit", result.stdout)

    def test_protect_hides_findings_and_unprotect_restores_them(self):
        project = self.repo("alpha", {"CLAUDE.md": "mine\n"})
        env = {"MKPROJ_STATE_DIR": str(self.state)}
        command("bash", ROOT/"bootstrap.sh", "protect", project, env=env)
        rows = self.lines(self.audit("--porcelain"))
        self.assertEqual([r[0] for r in rows], ["PROTECTED"])
        self.assertFalse((project/".mkproj").exists())
        ledger = json.loads((self.state/"ledger.json").read_text())
        self.assertEqual(ledger[str(project)], {"protected": True})
        command("bash", ROOT/"bootstrap.sh", "unprotect", project, env=env)
        self.assertIn("RENAME", {r[0] for r in self.lines(self.audit("--porcelain", ok=False))})

    def test_protect_is_stored_in_mkproj_and_keeps_other_keys(self):
        project = self.repo("alpha", {"CLAUDE.md": "mine\n"})
        (project/".mkproj").write_text(json.dumps({"format": 1, "mkproj_version": "9.9.9", "files": {"x": 1}, "agent": "claude"}))
        command("bash", ROOT/"bootstrap.sh", "protect", project, env={"MKPROJ_STATE_DIR": str(self.state)})
        data = json.loads((project/".mkproj").read_text())
        self.assertEqual((data["protected"], data["files"], data["agent"]), (True, {"x": 1}, "claude"))
        self.assertFalse(self.state.exists())

    def test_declined_finding_shows_its_date_and_still_counts(self):
        project = self.repo("alpha", {"CLAUDE.md": "mine\n"})
        (project/".mkproj").write_text(json.dumps({
            "format": 1, "mkproj_version": "9.9.9", "files": {}, "agent": "claude",
            "declined": {"RENAME:cc-alpha": "2026-01-02"}}))
        result = self.audit("--porcelain", ok=False)
        rows = {r[0]: r[2] for r in self.lines(result)}
        self.assertIn("declined 2026-01-02", rows["RENAME"])
        self.assertNotIn("declined", rows["DRIFT"])
        self.assertEqual(result.returncode, 2)

    def test_live_claude_session_blocks_but_idle_shell_does_not(self):
        project = self.repo("alpha", {"CLAUDE.md": "mine\n"})
        stubs = self.base/"bin"; stubs.mkdir()
        # No exec: the bash process must keep "claude" in its command line, as node does for the real one.
        (stubs/"claude").write_text("#!/bin/bash\nsleep 20\n"); (stubs/"claude").chmod(0o755)
        shell = subprocess.Popen(["bash", "-c", "sleep 30"], cwd=project)
        try:
            idle = [r for r in self.lines(self.audit("--porcelain", ok=False)) if r[0] == "BLOCKED"]
            self.assertEqual(idle, [])
            live = subprocess.Popen([str(stubs/"claude")], cwd=project)
            try:
                blocked = [r for r in self.lines(self.audit("--porcelain", ok=False)) if r[0] == "BLOCKED"]
            finally:
                live.terminate(); live.wait()
        finally:
            shell.terminate(); shell.wait()
        self.assertEqual(len(blocked), 1)
        self.assertRegex(blocked[0][2], r"live session \d+:claude")

    def test_unknown_option_and_porcelain_scope(self):
        self.assertNotEqual(self.audit("--apply", ok=False).returncode, 0)
        bad = command("bash", ROOT/"bootstrap.sh", "status", self.root, "--porcelain", ok=False)
        self.assertNotEqual(bad.returncode, 0)



PWSH = shutil.which("pwsh")

class IgnoreAndWorktreeTests(unittest.TestCase):
    """Private and worktree paths are ignored in every template and every mode that writes a project."""

    TEMPLATES = sorted(p.name for p in (ROOT/"templates").iterdir() if (p/"project").is_dir())
    PRIVATE = [".claude/worktrees/x/a.py", ".worktrees/x/a.py", ".codex/worktrees/x/a.py",
               ".claude/settings.local.json", ".claude/private-identifiers.txt",
               ".claude/agent-memory-local/a.md", "CLAUDE.local.md", "AGENTS.override.md",
               ".codex/auth.json", ".codex/history.jsonl", ".codex/sessions/a", ".codex/log/a",
               ".env", ".env.local", "sub/.env", "secrets/a", "a.pem", "a.key", "a.p12", "a.pfx", "a.ppk",
               "id_rsa", "id_ecdsa", "id_ed25519", ".netrc", "responses/a", "backups/a", ".mkproj",
               "tNEXT-SESSION.md"]
    PUBLIC = [".env.example", ".worktreeinclude", "id_rsa.pub", ".claude/settings.json", ".codex/config.toml",
              ".claude/private-identifiers.txt.example", "tests/test_a.py", "README.md"]

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-ignore-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.env = {"MKPROJ_STATE_DIR": str(self.base/"state")}

    def mkproj(self, *args, **kwargs):
        return command("bash", ROOT/"bootstrap.sh", *args, env=self.env, **kwargs)

    def ignored(self, path, probe):
        return git(path, "check-ignore", "-q", "--no-index", "--", probe, ok=False).returncode == 0

    def assert_covered(self, path):
        self.assertEqual([p for p in self.PRIVATE if not self.ignored(path, p)], [])
        self.assertEqual([p for p in self.PUBLIC if self.ignored(path, p)], [])

    def managed(self, name, gitignore, extra=None):
        path = fixture_repo(self.base/"fleet"/name)
        (path/"CLAUDE.md").write_text("# mine\n")
        (path/".gitignore").write_text(gitignore)
        for rel, text in (extra or {}).items():
            (path/rel).parent.mkdir(parents=True, exist_ok=True)
            (path/rel).write_text(text)
        git(path, "add", "-Af"); git(path, "commit", "-qm", "work")
        command("bash", "-c", 'source "$1/bootstrap.sh"; TEMPLATE_DIR="$1/templates/claude-code"; '
                'registry_create "$2" "$MKPROJ_VERSION" "[]" claude', "t", ROOT, path)
        return path

    def test_every_template_covers_private_and_worktree_paths(self):
        self.assertIn("codex", self.TEMPLATES)
        for name in self.TEMPLATES:
            with self.subTest(template=name):
                path = fixture_repo(self.base/name)
                shutil.copy(ROOT/"templates"/name/"project/.gitignore", path)
                self.assert_covered(path)

    def test_every_template_ships_a_narrow_worktreeinclude(self):
        for name in self.TEMPLATES:
            with self.subTest(template=name):
                text = (ROOT/"templates"/name/"project/.worktreeinclude").read_text()
                active = [line for line in text.splitlines() if line and not line.startswith("#")]
                self.assertEqual(active, [".env", ".claude/private-identifiers.txt"])

    def test_new_project_gets_both_files_for_every_agent(self):
        for agent in ("claude", "codex", "none"):
            with self.subTest(agent=agent):
                path = self.base/agent; path.mkdir()
                command("bash", "-c", 'source "$1/bootstrap.sh"; TEMPLATE_DIR="$1/templates/codex"; PROJECT_DIR="$2"; '
                        'PROJECT_NAME=demo MODULE_NAME=demo SKILL_NAME=demo LAUNCH_AGENT="$3"; install_project_tree',
                        "t", ROOT, path, agent)
                git(path, "init", "-q")
                self.assertTrue((path/".worktreeinclude").is_file())
                self.assert_covered(path)

    def test_adopt_covers_every_path_and_keeps_existing_lines(self):
        for agent in ("claude", "codex"):
            with self.subTest(agent=agent):
                path = fixture_repo(self.base/f"old-{agent}")
                (path/"CLAUDE.md").write_text("# mine\n")
                (path/".gitignore").write_text("mine/")  # no newline at the end
                self.mkproj("adopt", path, f"--agent={agent}")
                self.assert_covered(path)
                self.assertTrue((path/".gitignore").read_text().startswith("mine/\n"))
                self.assertEqual([p.read_text() for p in (path/"backups").glob(".gitignore.*.bak")], ["mine/"])

    def test_scan_adds_lines_once_to_an_edited_gitignore(self):
        path = self.managed("edited", "mine/\n.claude/\n*.pem\n.mkproj\n")
        self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        text = (path/".gitignore").read_text()
        self.assertTrue(text.startswith("mine/\n.claude/\n*.pem\n.mkproj\n"))
        self.assertTrue(self.ignored(path, ".worktrees/x/a.py"))
        self.assertTrue(self.ignored(path, "tNEXT-SESSION.md"))
        # Already covered by a broader line or the same line: not written again.
        self.assertNotIn(".claude/worktrees/", text)
        self.assertEqual(text.count("*.pem"), 1)
        git(path, "add", "-A"); git(path, "commit", "-qm", "sync")
        self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        self.assertEqual((path/".gitignore").read_text(), text)

    def test_safe_update_adds_lines_to_an_edited_gitignore(self):
        path = self.managed("safe", "mine/\n.mkproj\n")
        self.mkproj("update", path, "--safe", ok=False)
        self.assertTrue(self.ignored(path, ".claude/worktrees/x/a.py"))
        self.assertTrue((path/".gitignore").read_text().startswith("mine/\n.mkproj\n"))

    def test_setup_completes_an_existing_gitignore(self):
        path = self.base/"sample"; path.mkdir()
        (path/".gitignore").write_text("mine/\n")
        command("bash", ROOT/"bootstrap.sh", "--agent=none", "--no-global", "sample",
                cwd=self.base, env=self.env, data="y\nn\ny\n")
        self.assert_covered(path)
        self.assertTrue((path/".gitignore").read_text().startswith("mine/\n"))

    def test_dirty_and_protected_projects_are_left_alone(self):
        dirty = self.managed("dirty", "mine/\n.mkproj\n")
        (dirty/"wip.txt").write_text("wip\n")
        guarded = self.managed("guarded", "mine/\n.mkproj\n")
        self.mkproj("protect", guarded)
        result = self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        for path in (dirty, guarded):
            self.assertEqual((path/".gitignore").read_text(), "mine/\n.mkproj\n", path)
        self.assertIn("uncommitted changes", result.stdout + result.stderr)

    def test_scan_writes_nothing_into_dirty_or_protected_projects(self):
        def contents(path):
            return {str(p.relative_to(path)): p.read_bytes() for p in path.rglob("*")
                    if p.is_file() and ".git" not in p.relative_to(path).parts}
        dirty = self.managed("dirty", "mine/\n.mkproj\n")
        (dirty/"wip.txt").write_text("wip\n")
        guarded = self.managed("guarded", "mine/\n.mkproj\n")
        self.mkproj("protect", guarded)
        loose = fixture_repo(self.base/"fleet"/"loose")  # not managed, uncommitted CLAUDE.md
        (loose/"CLAUDE.md").write_text("# mine\n")
        clean = self.managed("clean", "mine/\n.mkproj\n")
        before = {p: contents(p) for p in (dirty, guarded, loose)}
        result = self.mkproj("scan", self.base/"fleet", "--yes", "--agent=claude", ok=False)
        for path, files in before.items():
            self.assertEqual(contents(path), files, path)
        self.assertTrue((clean/".worktreeinclude").is_file())
        for text in ("skipped: uncommitted changes", "skipped: protected", "3 project(s) skipped"):
            self.assertIn(text, result.stdout + result.stderr)

    def test_scan_with_only_skipped_projects_exits_zero(self):
        path = self.managed("guarded", "mine/\n.mkproj\n")
        self.mkproj("protect", path)
        self.mkproj("scan", self.base/"fleet", "--yes")

    def test_a_line_that_matches_a_tracked_file_is_reported_not_added(self):
        path = self.managed("tracked", ".mkproj\n", {"certs/public.pem": "cert\n"})
        result = self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        self.assertFalse(self.ignored(path, "certs/public.pem"))
        self.assertTrue(self.ignored(path, "a.key"))
        self.assertIn("certs/public.pem", result.stdout + result.stderr)

    def test_lines_from_git_info_exclude_do_not_count(self):
        path = self.managed("local", ".mkproj\n")
        (path/".git/info/exclude").write_text(".worktrees/\n")
        self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        self.assertIn(".worktrees/", (path/".gitignore").read_text().splitlines())

    def registry(self, path, **changes):
        data = json.loads((path/".mkproj").read_text())
        if changes:
            data.update(changes)
            (path/".mkproj").write_text(json.dumps(data))
        return data

    def current_version(self):
        return re.search(r'^MKPROJ_VERSION="(.+)"', (ROOT/"bootstrap.sh").read_text(), re.M).group(1)

    def conflicting(self, name):
        """A project whose test.sh was changed by the user and by the template."""
        path = self.managed(name, ".mkproj\n", {"test.sh": "echo mine\n"})
        self.registry(path, mkproj_version="3.7.0", files={"test.sh": {
            "template_hash": "old", "installed_hash": "old", "status": "installed", "tier": "optional"}})
        return path

    def test_scan_does_not_treat_an_agent_worktree_as_a_project(self):
        path = self.managed("main", ".mkproj\n.claude/worktrees/\n.codex/worktrees/\n.worktrees/\n")
        trees = [path/".claude/worktrees/a", path/".codex/worktrees/b", path/".worktrees/c"]
        for tree in trees:
            git(path, "worktree", "add", "-q", "-b", tree.name, tree)
        result = self.mkproj("scan", self.base/"fleet", "--yes", "--agent=claude", ok=False)
        for tree in trees:
            self.assertFalse((tree/".mkproj").exists(), tree)
            self.assertEqual(git(tree, "status", "--porcelain").stdout, "")
            self.assertNotIn(str(tree), result.stdout + result.stderr)
        self.assertTrue((path/".worktreeinclude").is_file())
        # A worktree that is named on purpose is still found.
        named = self.mkproj("status", trees[0], ok=False)
        self.assertIn("no .mkproj", named.stdout)

    def test_scan_records_the_version_it_applied(self):
        path = self.managed("old", ".mkproj\n")
        self.registry(path, mkproj_version="3.7.0")
        self.mkproj("scan", self.base/"fleet", "--yes")
        self.assertEqual(self.registry(path)["mkproj_version"], self.current_version())

    def test_safe_update_keeps_the_old_version_because_it_skips_files(self):
        path = self.managed("old", ".mkproj\n")
        self.registry(path, mkproj_version="3.7.0")
        self.mkproj("update", path, "--safe")
        self.assertEqual(self.registry(path)["mkproj_version"], "3.7.0")

    def test_scan_that_keeps_a_user_file_succeeds(self):
        path = self.conflicting("kept")
        result = self.mkproj("scan", self.base/"fleet", "--yes")
        self.assertEqual((path/"test.sh").read_text(), "echo mine\n")
        self.assertIn("kept (conflict, --yes): test.sh", result.stdout + result.stderr)
        self.assertNotIn("mkproj failed", result.stdout + result.stderr)
        self.assertEqual(self.registry(path)["mkproj_version"], self.current_version())

    def test_conflict_answers_decide_the_update_result(self):
        for answer, code in (("u", 0), ("k", 0), ("d", 1), ("s", 1)):
            with self.subTest(answer=answer):
                path = self.conflicting(f"answer-{answer}")
                result = command("bash", "-c", 'source "$1/bootstrap.sh"; TEMPLATE_DIR="$1/templates/claude-code"; '
                                 'VERBOSE=false QUIET=false YES_MODE=false; '
                                 'show_conflict_ui() { printf "%s\\n" "$ANSWER"; }; update_project "$2" || exit 1',
                                 "t", ROOT, path, env={**self.env, "ANSWER": answer}, ok=False)
                self.assertEqual(result.returncode, code, result.stdout + result.stderr)
                version = "3.7.0" if answer == "s" else self.current_version()
                self.assertEqual(self.registry(path)["mkproj_version"], version)

    def test_scan_names_a_project_it_could_not_update(self):
        path = self.managed("blocked", ".mkproj\n", {"docs": "a file where the template has a folder\n"})
        self.registry(path, mkproj_version="3.7.0")
        good = self.managed("good", ".mkproj\n")
        result = self.mkproj("scan", self.base/"fleet", "--yes", ok=False)
        text = result.stdout + result.stderr
        self.assertEqual(result.returncode, 1, text)
        self.assertIn("could not write: docs/", text)
        self.assertRegex(text, r"1 project\(s\) need attention.*\n.*blocked")
        self.assertNotIn("mkproj failed", text)
        self.assertEqual(self.registry(path)["mkproj_version"], "3.7.0")
        self.assertEqual(self.registry(good)["mkproj_version"], self.current_version())


def pwsh_has(module, minimum="0.0"):
    if not PWSH:
        return False
    probe = subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-Command",
                            f"if (Get-Module -ListAvailable -Name {module} | Where-Object {{ $_.Version -ge [version]'{minimum}' }}) {{ exit 0 }} exit 1"],
                           capture_output=True, timeout=60)
    return probe.returncode == 0

HAS_PESTER = pwsh_has("Pester", "5.0")
HAS_ANALYZER = pwsh_has("PSScriptAnalyzer")


class ConnectAndNameTests(unittest.TestCase):
    """mkproj connect (connect.ps1 / connect.sh), the kebab-case rule for new names, name_prefix."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-connect-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.env = {"MKPROJ_CONFIG_DIR": str(self.base/"cfg"), "MKPROJ_REMOTE_HOST": None, "MKPROJ_REMOTE_USER": None,
                    "MKPROJ_STATE_DIR": str(self.base/"state")}

    def conf(self, host="beastie.example", user="pat"):
        (self.base/"cfg").mkdir(exist_ok=True)
        (self.base/"cfg/remote.conf").write_text(f"host={host}\nuser={user}\n")

    def project(self, name="cc-demo", gitignore=True):
        path = self.base/name
        path.mkdir()
        if gitignore:
            (path/".gitignore").write_text(".env\n")
        return path

    def connect(self, path, *extra, ok=True, env=None):
        return command("bash", ROOT/"bootstrap.sh", "connect", path, *extra, env={**self.env, **(env or {})}, ok=ok)

    def test_writes_both_scripts_with_the_project_values(self):
        self.conf()
        path = self.project()
        self.connect(path)
        ps1 = (path/"connect.ps1").read_text()
        sh = (path/"connect.sh").read_text()
        self.assertIn("[string]$HostName = 'beastie.example'", ps1)
        self.assertIn("[string]$User = 'pat'", ps1)
        self.assertIn("[string]$Session = 'cc-demo-rc'", ps1)
        self.assertIn(f"[string]$RemoteDir = '{path}'", ps1)
        self.assertIn("[string]$AgentCommand = 'claude remote-control'", ps1)
        self.assertIn("HOST=\"${MKPROJ_REMOTE_HOST:-beastie.example}\"", sh)
        self.assertIn("SESSION='cc-demo-rc'", sh)
        self.assertNotIn("@@", ps1 + sh)
        self.assertTrue(os.access(path/"connect.sh", os.X_OK))
        command("bash", "-n", path/"connect.sh")
        self.assertEqual((path/".gitignore").read_text().split(), [".env", "connect.ps1", "connect.sh"])
        for data in (ps1.encode(), sh.encode()):
            data.decode("ascii")
            self.assertNotIn(b"\r", data)

    def test_the_usual_projects_folder_is_written_with_a_tilde(self):
        self.conf()
        home = self.base/"home"
        (home/"Projects").mkdir(parents=True)
        path = home/"Projects/cc-demo"
        path.mkdir()
        self.connect(path, env={"HOME": str(home)})
        self.assertIn("REMOTE_DIR='~/Projects/cc-demo'", (path/"connect.sh").read_text())

    def test_conf_file_is_created_and_env_overrides_it(self):
        path = self.project()
        self.connect(path)
        conf = (self.base/"cfg/remote.conf").read_text()
        self.assertRegex(conf, r"(?m)^host=\S+$")
        self.assertRegex(conf, r"(?m)^user=\S+$")
        self.connect(path, env={"MKPROJ_REMOTE_HOST": "other.example", "MKPROJ_REMOTE_USER": "sam"})
        self.assertIn("[string]$HostName = 'other.example'", (path/"connect.ps1").read_text())
        self.assertIn("[string]$User = 'sam'", (path/"connect.ps1").read_text())
        self.conf(host="bad host", user="pat")
        result = self.connect(path, ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("host is missing or not valid", result.stderr)

    def test_codex_project_runs_codex_and_agent_comes_from_mkproj_file(self):
        self.conf()
        path = self.project("cx-demo")
        (path/".mkproj").write_text(json.dumps({"format": 1, "agent": "codex", "files": {}}))
        self.connect(path)
        self.assertIn("[string]$AgentCommand = 'codex'", (path/"connect.ps1").read_text())
        self.connect(path, "--agent=claude")
        self.assertIn("[string]$AgentCommand = 'claude remote-control'", (path/"connect.ps1").read_text())

    def test_rerun_keeps_files_and_an_edited_script_is_backed_up(self):
        self.conf()
        path = self.project()
        self.connect(path)
        before = (path/"connect.sh").read_text()
        self.connect(path)
        self.assertFalse((path/"backups").exists())
        (path/"connect.sh").write_text(before + "# my edit\n")
        self.connect(path)
        self.assertEqual((path/"connect.sh").read_text(), before)
        saved = list((path/"backups").glob("connect-*/connect.sh"))
        self.assertEqual(len(saved), 1)
        self.assertIn("# my edit", saved[0].read_text())
        self.assertEqual((path/".gitignore").read_text().split().count("connect.sh"), 1)

    def test_rejects_a_folder_name_the_scripts_cannot_carry(self):
        self.conf()
        path = self.project("Bad Name")
        result = self.connect(path, ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not a valid project name", result.stderr)

    def test_powershell_script_parses(self):
        pwsh = shutil.which("pwsh")
        if not pwsh:
            self.skipTest("pwsh is not installed")
        self.conf()
        path = self.project()
        self.connect(path)
        result = command(pwsh, "-NoProfile", "-Command",
                         "$e=$null;[void][System.Management.Automation.Language.Parser]::ParseFile($env:F,[ref]$null,[ref]$e);$e.Count",
                         env={"F": str(path/"connect.ps1")})
        self.assertEqual(result.stdout.strip(), "0")

    def test_new_names_use_hyphens_and_old_ones_still_work(self):
        result = command("bash", ROOT/"bootstrap.sh", "my_tool", cwd=self.base, env=self.env, data="", ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Try: my-tool", result.stderr)
        self.assertFalse((self.base/"my_tool").exists())
        old = fixture_repo(self.base/"old_tool")
        result = command("bash", ROOT/"bootstrap.sh", "audit", old, "--porcelain", env=self.env, ok=False)
        self.assertNotIn("Try:", result.stderr)

    def test_name_prefix_in_mkproj_overrides_the_template_prefix(self):
        fleet = self.base/"fleet"; fleet.mkdir()
        def project(name, **fields):
            path = fixture_repo(fleet/name)
            (path/"CLAUDE.md").write_text("mine\n")
            git(path, "add", "-A"); git(path, "commit", "-qm", "setup")
            (path/".mkproj").write_text(json.dumps({"format": 1, "mkproj_version": "9.9.9", "files": {},
                                                    "agent": "claude", "template_name": "powershell", **fields}))
        project("cc-keeper", name_prefix="cc-")
        project("keeper", name_prefix="cc-")
        project("ps-plain")
        project("ps-bad", name_prefix="bad")
        project("bad", name_prefix="bad")
        result = command("bash", ROOT/"bootstrap.sh", "audit", fleet, "--porcelain", env=self.env, ok=False)
        renames = {row[1]: row[2] for row in (line.split("\t") for line in result.stdout.splitlines()) if row[0] == "RENAME"}
        self.assertEqual(renames, {"keeper": "keeper -> cc-keeper", "bad": "bad -> ps-bad"})


class PowerShellTemplateTests(unittest.TestCase):
    """templates/powershell: built from claude-code plus overlays/powershell, ps- prefix, Pester."""

    BASE = ROOT/"templates/claude-code"
    PS = ROOT/"templates/powershell"
    OVERLAY = ROOT/"overlays/powershell"

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="mkproj-ps-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()

    def shell(self, text, *args, **kwargs):
        return command("bash", "-c", 'set -euo pipefail; source "$1/bootstrap.sh"; shift; ' + text,
                       "test", ROOT, *args, **kwargs)

    def render_project(self, name="ps-demo"):
        project = self.base/name
        shutil.copytree(self.PS/"project", project)
        for path in project.rglob("*"):
            if path.is_file() and b"{{PROJECT_NAME}}" in path.read_bytes():
                path.write_bytes(path.read_bytes().replace(b"{{PROJECT_NAME}}", name.encode()))
        return project

    def test_committed_template_matches_its_build(self):
        command("bash", ROOT/"scripts/build-templates.sh", "--check")

    def test_build_check_reports_drift(self):
        work = self.base/"repo"
        (work/"scripts").mkdir(parents=True)
        shutil.copy(ROOT/"scripts/build-templates.sh", work/"scripts")
        shutil.copytree(ROOT/"templates", work/"templates")
        shutil.copytree(ROOT/"overlays", work/"overlays")
        command("bash", work/"scripts/build-templates.sh", "--check")
        (work/"templates/claude-code/claude/hooks/notify.sh").write_text("#!/bin/bash\n# changed\n")
        result = command("bash", work/"scripts/build-templates.sh", "--check", ok=False)
        self.assertEqual(result.returncode, 1)
        self.assertIn("templates/powershell is out of date", result.stderr)
        command("bash", work/"scripts/build-templates.sh")
        command("bash", work/"scripts/build-templates.sh", "--check")

    def test_shared_files_equal_the_base_and_appends_keep_the_base_first(self):
        overlay = {str(p.relative_to(self.OVERLAY)) for p in self.OVERLAY.rglob("*") if p.is_file()}
        for path in self.BASE.rglob("*"):
            if not path.is_file():
                continue
            rel = str(path.relative_to(self.BASE))
            built = (self.PS/rel).read_bytes()
            if rel == "project/AGENTS.md":
                continue  # generated from each template's own CLAUDE.md
            if rel + ".append" in overlay:
                self.assertTrue(built.startswith(path.read_bytes()), rel)
                self.assertTrue(built.endswith((self.OVERLAY/(rel + ".append")).read_bytes()), rel)
            elif rel not in overlay:
                self.assertEqual(built, path.read_bytes(), rel)

    def test_agents_md_is_a_self_contained_copy_of_claude_md(self):
        for template in (self.BASE, self.PS):
            claude = (template/"project/CLAUDE.md").read_text()
            agents = (template/"project/AGENTS.md").read_text()
            self.assertTrue(agents.startswith("# AGENTS.md\n"), template)
            self.assertNotIn("entry point", agents)
            self.assertNotIn("CLAUDE.md in this directory", agents)
            self.assertNotIn(".claude/rules", agents)
            self.assertIn("## Codex-specific behavior", agents)
            self.assertIn("## Response format", agents)
            # The generator joins 2 lines into 1 and rewrites 2 paragraphs; nothing else changes.
            self.assertEqual(len(agents.splitlines()) - len(claude.splitlines()), -1)
        self.assertIn("PowerShell", (self.PS/"project/AGENTS.md").read_text())
        self.assertNotIn("PowerShell", (self.BASE/"project/AGENTS.md").read_text())

    def test_build_regenerates_agents_md_and_stops_when_claude_md_changes_shape(self):
        work = self.base/"repo"
        (work/"scripts").mkdir(parents=True)
        shutil.copy(ROOT/"scripts/build-templates.sh", work/"scripts")
        shutil.copytree(ROOT/"templates", work/"templates")
        shutil.copytree(ROOT/"overlays", work/"overlays")
        build = work/"scripts/build-templates.sh"
        claude = work/"templates/claude-code/project/CLAUDE.md"
        claude.write_text(claude.read_text() + "\nExtra rule for everyone.\n")
        stale = command("bash", build, "--check", ok=False)
        self.assertEqual(stale.returncode, 1)
        self.assertIn("templates/claude-code/project/AGENTS.md is out of date", stale.stderr)
        command("bash", build)
        command("bash", build, "--check")
        for template in ("claude-code", "powershell"):
            self.assertIn("Extra rule for everyone.", (work/f"templates/{template}/project/AGENTS.md").read_text())
        claude.write_text(claude.read_text().replace("AGENTS.md is only an entry point", "AGENTS.md is a pointer"))
        broken = command("bash", build, ok=False)
        self.assertNotEqual(broken.returncode, 0)
        self.assertIn("no longer contains the text AGENTS.md is built from", broken.stderr)

    def test_codex_project_gets_the_full_directives_in_agents_md(self):
        for template in ("claude-code", "powershell"):
            project = self.base/f"codex-{template}"
            command("bash", "-c", 'set -euo pipefail; source "$1/bootstrap.sh"; '
                    'TEMPLATE_DIR="$1/templates/$2"; LAUNCH_AGENT=codex; PROJECT_NAME=demo; MODULE_NAME=demo; '
                    'PROJECT_DIR="$3"; install_project_tree',
                    "test", ROOT, template, project)
            self.assertFalse((project/"CLAUDE.md").exists(), template)
            agents = (project/"AGENTS.md").read_text()
            self.assertTrue(agents.startswith("# AGENTS.md\n"), template)
            self.assertIn("## Codex-specific behavior", agents)

    def test_powershell_files_have_bom_lf_and_ascii(self):
        for rel in ("project/src/program.ps1", "project/tests/program.Tests.ps1", "project/test.ps1",
                    "project/PSScriptAnalyzerSettings.psd1"):
            data = (self.PS/rel).read_bytes()
            self.assertTrue(data.startswith(b"\xef\xbb\xbf"), rel)
            self.assertNotIn(b"\r\n", data, rel)
            data[3:].decode("ascii")

    def test_template_prefix_and_name_lookup(self):
        out = self.shell('template_prefix powershell; template_prefix claude-code; echo "[$(template_for_name ps-tool)]"; '
                         'echo "[$(template_for_name tool)]"; echo "[$(template_for_name ps-)]"').stdout
        self.assertEqual(out, "ps-\n[powershell]\n[]\n[]\n")

    def test_target_name_prefers_the_template_prefix(self):
        out = self.shell('for n in tool cc-tool cx-ps-tool ps-tool; do _rn_target_name "$n" claude ps-; done; '
                         '_rn_target_name ps-tool claude; _rn_target_name tool claude').stdout.split()
        self.assertEqual(out, ["ps-tool", "ps-tool", "ps-tool", "ps-tool", "ps-tool", "cc-tool"])

    def test_registry_records_template_name(self):
        project = self.base/"p"; project.mkdir()
        self.shell('registry_create "$1" 9.9.9 "[]" claude powershell', project)
        data = json.loads((project/".mkproj").read_text())
        self.assertEqual((data["template_name"], data["agent"]), ("powershell", "claude"))
        self.shell('registry_create "$1" 9.9.9 "[]" claude', project)
        self.assertNotIn("template_name", json.loads((project/".mkproj").read_text()))

    def fake_bin(self, *names):
        bin_dir = self.base/"bin"; bin_dir.mkdir(exist_ok=True)
        for name in names:
            path = bin_dir/name
            path.write_text('#!/bin/bash\nprintf "%s\\n" "$@" > "$FAKE_ARGS"\n')
            path.chmod(0o755)
        return bin_dir

    def test_setup_does_not_wrap_itself_in_screen(self):
        # The launch choice (tmux, screen, bash) is asked near the end; setup no longer restarts in screen.
        bin_dir = self.fake_bin("screen", "tmux")
        args_file = self.base/"screen-args"
        env = {"STY": None, "TMUX": None, "FAKE_ARGS": str(args_file), "PATH": f"{bin_dir}:{os.environ['PATH']}"}
        command("bash", ROOT/"bootstrap.sh", "ps-demo", cwd=self.base, env=env, data="", ok=False)
        self.assertFalse(args_file.exists())

    def test_launch_menu_choices_and_defaults(self):
        cases = (("1", "claude/cli"), ("2", "codex/cli"), ("3", "claude/desktop"), ("4", "codex/desktop"),
                 ("5", "none/cli"), ("", "claude/cli"))
        bin_dir = self.fake_bin()
        for answer, expected in cases:
            out = self.shell('PATH="$1"; PROJECT_NAME=ps-x; TEMPLATE_NAME=powershell; '
                             'prompt_launch_agent; echo "$LAUNCH_AGENT/$LAUNCH_CLIENT"', bin_dir, data=answer + "\n").stdout
            self.assertEqual(out.strip(), expected, answer)
        result = self.shell('PATH="$1"; PROJECT_NAME=x; TEMPLATE_NAME=t; prompt_launch_agent',
                            bin_dir, data="9\n", ok=False)
        self.assertNotEqual(result.returncode, 0)

    def test_audit_expects_ps_prefix_for_powershell_projects(self):
        fleet = self.base/"fleet"; fleet.mkdir()
        def project(name, template=None):
            path = fixture_repo(fleet/name)
            (path/"CLAUDE.md").write_text("mine\n")
            git(path, "add", "-A"); git(path, "commit", "-qm", "setup")
            if template:
                (path/".mkproj").write_text(json.dumps({"format": 1, "mkproj_version": "9.9.9", "files": {},
                                                        "agent": "claude", "template_name": template}))
        project("tool", "powershell")
        project("cc-old", "powershell")
        project("ps-good", "powershell")
        project("ps-unmanaged")
        result = command("bash", ROOT/"bootstrap.sh", "audit", fleet, "--porcelain",
                         env={"MKPROJ_STATE_DIR": str(self.base/"state")}, ok=False)
        renames = {row[1]: row[2] for row in (line.split("\t") for line in result.stdout.splitlines()) if row[0] == "RENAME"}
        self.assertEqual(renames, {"tool": "tool -> ps-tool", "cc-old": "cc-old -> ps-old"})

    def test_self_test_passes_on_the_powershell_template(self):
        result = command("bash", ROOT/"bootstrap.sh", "--test", "--template", "powershell")
        self.assertIn("PASS  .mkproj template_name powershell", result.stdout)
        self.assertIn("All checks passed", result.stdout)
        if PWSH:
            self.assertIn("PASS  parses: src/program.ps1", result.stdout)

    @unittest.skipUnless(HAS_PESTER and HAS_ANALYZER, "pwsh with Pester 5+ and PSScriptAnalyzer required")
    def test_template_lint_and_pester_tests_pass(self):
        project = self.render_project()
        result = subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-File", str(project/"test.ps1")],
                                cwd=project, capture_output=True, text=True, timeout=300)
        self.assertEqual(result.returncode, 0, result.stdout[-4000:] + result.stderr[-2000:])
        self.assertIn("PSScriptAnalyzer: no findings", result.stdout)

    @unittest.skipUnless(HAS_PESTER, "pwsh with Pester 5+ required")
    def test_auto_test_hook_reports_failing_pester_tests(self):
        project = self.render_project()
        git(project, "init", "-q")
        hook = self.PS/"claude/hooks/auto-test.sh"
        payload = json.dumps({"tool_input": {"file_path": str(project/"src/program.ps1")}})
        quiet = subprocess.run(["bash", str(hook)], cwd=project, input=payload, capture_output=True, text=True, timeout=300)
        self.assertEqual((quiet.returncode, quiet.stdout), (0, ""))
        tests = project/"tests/program.Tests.ps1"
        tests.write_text(tests.read_text(encoding="utf-8-sig") + "\nDescribe 'forced' { It 'fails' { 1 | Should -Be 2 } }\n",
                         encoding="utf-8-sig")
        loud = subprocess.run(["bash", str(hook)], cwd=project, input=payload, capture_output=True, text=True, timeout=300)
        self.assertEqual(loud.returncode, 0)
        self.assertIn("auto-test: failures in tests/program.Tests.ps1", loud.stdout)
        self.assertIn("forced.fails", loud.stdout)


if __name__=="__main__":
    unittest.main()
