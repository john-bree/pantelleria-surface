# ── Nix config evaluation ──────────────────────────────────

eval host:
    #!/usr/bin/env bash
    # nixosConfigurations and darwinConfigurations share one gate: a darwin
    # host cross-evaluates fine from the Linux hosts, it just cannot build.
    # The git fetcher sees tracked files only, like `.#` does — a plain path
    # would also pick up untracked files and report a false green.
    nix eval --json --show-trace --impure --expr '
      let
        f = builtins.getFlake ("git+file://" + toString ./.);
        h = "{{ host }}";
      in (f.nixosConfigurations.${h} or f.darwinConfigurations.${h}).config.system.build.toplevel.drvPath'

dry host:
    nixos-rebuild dry-build --flake .#{{ host }} --show-trace

# ── Behavioral VM tests ────────────────────────────────

# nixosTest boots a real NixOS VM (QEMU) and asserts service behavior — the
# layer eval/lint cannot reach. Heavy; deliberately not part of just lint.
vm-test name="radicle-vm":
    nix build -L ".#checks.x86_64-linux.{{ name }}"

# ── Linting ────────────────────────────────────────────────

lint:
    #!/usr/bin/env bash
    set -euo pipefail
    fail=0
    echo "Running nix fmt..."
    nix fmt -- --fail-on-change || fail=1
    echo "Running statix check..."
    statix check . || fail=1
    echo "Running deadnix..."
    deadnix --fail . || fail=1
    echo "Validating configs against JSON schemas..."
    just lint-schema || fail=1
    echo "Linting new/changed skills (MD043 template)..."
    just lint-skills || fail=1
    exit $fail

# Nix's module system type-checks .nix options, but readFile'd co-located
# configs are opaque strings to it — schema validation is their only type
# check. Find schemas via the config's own "$schema" key, co-located
# *.schema.json / schemas/ dirs, or SchemaStore (--builtin-schema).
lint-schema:
    #!/usr/bin/env bash
    set -euo pipefail
    fail=0
    cjs() { nix shell nixpkgs#check-jsonschema -c check-jsonschema "$@" || fail=1; }
    cjs --schemafile modules/features/helix/schemas/config.schema.json modules/features/helix/config.toml
    cjs --schemafile modules/features/helix/schemas/languages.schema.json modules/features/helix/languages.toml
    cjs --schemafile modules/features/noctalia/config.schema.json modules/features/noctalia/config.json
    cjs --builtin-schema vendor.github-workflows .github/workflows/deploy-site.yml
    cjs --schemafile sites/dev-resume/schemas/resume.schema.json \
        data/resume.json sites/dev-resume/data/resume.json \
        sites/dev-resume/data/json_resume/en.json sites/dev-resume/data/resume.variants/*.json
    exit $fail

# Lint only ADDED SKILL.md files vs the recorded baseline. Policy
# (2026-10-16): new skills must conform to the template at birth; legacy
# skills are migrated to it deliberately, as their own units ("fix as we
# go") — incidental edits do not force a template rewrite mid-task.
# Bump the baseline ONLY for bulk skill imports.
skill-lint-base := ""

lint-skills:
    #!/usr/bin/env bash
    set -euo pipefail
    base="{{ skill-lint-base }}"
    [ -z "$base" ] && base=$(cat scripts/.skill-lint-baseline 2>/dev/null || echo origin/main)
    if ! git cat-file -e "$base" 2>/dev/null; then echo "skill lint: base $base not found, skipping"; exit 0; fi
    mapfile -t changed < <(
      git diff --name-only --diff-filter=A "$base" -- 'skills/**/SKILL.md' '.agents/skills/**/SKILL.md'
      git ls-files --others --exclude-standard -- 'skills/**/SKILL.md' '.agents/skills/**/SKILL.md'
    )
    if [ ${#changed[@]} -eq 0 ]; then echo "no changed skills"; exit 0; fi
    exec markdownlint-cli2 "${changed[@]}"

lint-fix:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Fixing with nix fmt..."
    nix fmt
    echo "Fixing with statix..."
    statix fix .
    echo "Fixing with deadnix..."
    deadnix --edit .
    echo "Lint fix complete"

# jj-land message: lint-gated jj commit (fixers → full gate → commit; push stays manual)
jj-land message:
    #!/usr/bin/env bash
    set -euo pipefail
    # Fixers run first so nix fmt's --fail-on-change doesn't abort with
    # unapplied fixes; the commit then includes whatever they changed.
    [ -d .jj ] || { echo "jj-land: not a jj repo (no .jj/)" >&2; exit 1; }
    just lint-fix
    just lint
    msg="{{ message }}"
    jj commit -m "$msg"
    echo "Committed: $msg"
    echo "Push is manual: jj bookmark set main -r @- && jj git push"

# ── Agent skills ───────────────────────────────────────────

sync-feynman-skills:
    #!/usr/bin/env bash
    set -euo pipefail
    # Feynman skills are a vendor sync (feynman.is) — tier 2 since the
    # 2026-11 curation: search-only in the archive, never auto-loaded.
    target="/home/john/src/skills-tmp/skill-archive/feynman"
    rm -rf "$target"
    curl -fsSL https://feynman.is/install-skills | bash -s -- --dir "$target"
    printf '%s\n' 'prompts/' 'AGENTS.md' 'CONTRIBUTING.md' > "$target/.fdignore"
    (cd /home/john/src/skills-tmp && ./scripts/skills-index.sh)
    count=$(find "$target" -name 'SKILL.md' | wc -l)
    echo "Synced $count feynman skills to the archive (tier 2); commit skills-tmp"

# ── Publish surface ────────────────────────────────────────

# Force-publish the public surface from current canonical main (RDC-MJRJ):
# the same script publish-surface.timer runs, without the sha guard.
# jehoel-only — needs the sops-rendered env (modules/features/publish-surface.nix).
publish-surface:
    #!/usr/bin/env bash
    set -euo pipefail
    set -a
    source /run/secrets/rendered/publish-surface-env
    set +a
    scripts/publish-surface.sh --force

# ── Personal sites ─────────────────────────────────────────

build-resume variant="generalist":
    cd sites/dev-resume && python3 scripts/build-resume.py {{ variant }} && hugo --minify

resume-variants:
    cd sites/dev-resume && python3 scripts/build-resume.py

# mortlake.systems: build locally, upload the assets — Cloudflare never
# builds, and no GitHub repo is involved (company-site spec).
site-deploy:
    #!/usr/bin/env bash
    set -euo pipefail
    cd sites/mortlake-systems
    npm run build
    sops exec-env ../../modules/features/secrets.yaml '
      export CLOUDFLARE_API_TOKEN="$(printenv cf-hosts-token)"
      export CLOUDFLARE_ACCOUNT_ID=82a1b979481ada938e0ad6311317db7a
      nix shell nixpkgs#wrangler -c wrangler deploy'

# ── pi-tracer extension ────────────────────────────────────

# The extension's only check: byte-level protobuf assertions, plus the
# python schema round-trip when the Phoenix venv is present (skip otherwise).
pi-tracer-selftest:
    cd pi-extensions/pi-tracer && bun tests/selftest.ts

# ── Off-box builds for arariel ─────────────────────────────

# Etude's Vite build spikes past the VPS's 2G — build web/dist here and
# ship it at hosting time (PNT-2T36). Pin bumps: edit etude_rev.
etude_rev := "v3.9.7"
etude-build:
    #!/usr/bin/env bash
    set -euo pipefail
    d="$HOME/src/etude"
    if [ ! -d "$d/.git" ]; then
      git clone https://github.com/Zibhelina/etude "$d"
    fi
    git -C "$d" fetch --tags origin
    git -C "$d" checkout --detach "{{ etude_rev }}"
    (cd "$d" && npm ci --no-audit --no-fund && npm run build)
    echo "dist ready: $d/web/dist"

# Ship the pinned checkout (runtime + built web/dist + node_modules —
# all pure JS/wasm) to arariel; the etude module serves from there.
etude-push: etude-build
    #!/usr/bin/env bash
    set -euo pipefail
    ssh john@arariel 'sudo install -d -o john -g users /var/lib/etude/app'
    rsync -a --delete --exclude=.git "$HOME/src/etude/" john@arariel:/var/lib/etude/app/
    echo "pushed to arariel:/var/lib/etude/app"

# Terramentor: npm ci + vite build off-box (better-sqlite3 is native but
# both hosts are x86_64-linux on the same nixpkgs node 24 — ABI matches).
terramentor_rev := "v1.9.0"
terramentor-build:
    #!/usr/bin/env bash
    set -euo pipefail
    d="$HOME/src/terramentor"
    if [ ! -d "$d/.git" ]; then
      git clone https://github.com/ValeraZSD/terramentor "$d"
    fi
    git -C "$d" fetch --tags origin
    git -C "$d" checkout --detach "{{ terramentor_rev }}"
    # better-sqlite3 compiles when no prebuilt matches — gyp needs the
    # toolchain, which the slim system profile doesn't carry.
    nix shell nixpkgs#gnumake nixpkgs#gcc nixpkgs#python3 -c bash -c "cd '$d' && npm ci --no-audit --no-fund && npm run build"
    echo "build ready: $d/dist"

terramentor-push: terramentor-build
    #!/usr/bin/env bash
    set -euo pipefail
    ssh john@arariel 'sudo install -d -o john -g users /var/lib/terramentor/app'
    rsync -a --delete --exclude=.git "$HOME/src/terramentor/" john@arariel:/var/lib/terramentor/app/
    echo "pushed to arariel:/var/lib/terramentor/app"
