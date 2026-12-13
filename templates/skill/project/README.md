# {{PROJECT_NAME}}

The `/{{SKILL_NAME}}` skill for Claude Code.

## Install

```bash
bash install.sh
```

`install.sh` copies every file in `skill/` to `~/.claude/skills/{{SKILL_NAME}}/`. A file that is already identical is reported and left alone. An installed file that differs is copied to `~/.claude/backups/` first. Run it again after each update.

## Test

```bash
bash test.sh
```

## Layout

| Path | Contents |
|------|----------|
| `skill/SKILL.md` | The skill. Its `name:` line sets the install folder. |
| `skill/` | Helper scripts the skill calls. All of them are installed. |
| `install.sh` | Copies `skill/` into `~/.claude/skills/`. |
| `tests/` | `test_*.sh` and `test_*.py`, run by `test.sh`. |
