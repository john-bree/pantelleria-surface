# Pi — primary AI coding agent (pi.dev). Uses TOML-based hooks and
# TypeScript extensions (not MCP-native).
#
# In nixpkgs as `pi-coding-agent` (buildNpmPackage). Binary is `pi`.
# The nixpkgs package wraps pi with ripgrep and fd on PATH.
#
# Pi extensions need npm at runtime (they install to ~/.pi/agent/npm/);
# nodejs is declared in systemPackages below so the dependency travels
# with this module (prime-agent also requires Node.js 22.8.0+).
#
# Pi has MCP support (user-level ~/.pi/agent/mcp.json + project .pi/mcp.json)
# but the house default stays CLI-first — MCP servers are wired in only when
# a tool has no usable CLI (see docs/mcp.md).
#
# Pi has native Z.AI support built in:
#   /login zai
#   /model glm-5.4  (model entry added via pi-models.json — pi 1.5.2's
#                    bundled catalog predates glm-5.4)
# The built-in zai provider uses baseUrl: https://api.z.ai/api/coding/paas/v4
# with correct compat flags (thinkingFormat: "zai", supportsDeveloperRole: false).
#
# Also includes Prime Agent (PrimeIntellect) — a self-improving RLM agent
# built on top of pi. Adds persistent IPython control environment and
# Continual Harness state. Config: ~/.prime/agent/
# Binary: prime-agent. Requires Node.js 22.8.0+ at runtime.
# Both pi and prime-agent are also in numtide/llm-agents.nix, but pi is
# already in nixpkgs (pi-coding-agent) which is simpler to consume.
# prime-agent comes from llm-agents.nix (not yet in nixpkgs).
#
# Versions at last audit:
#   pi-coding-agent 1.5.2 (nixpkgs)
#   prime-agent     0.7.2  (llm-agents.nix)
# auth.json format unchanged — {"zai":{"type":"api_key","key":...}} matches
# ApiKeyCredential, the AuthStorageData value type, in pi 1.5.2 type defs.
#
# TODO: Context enrichment stack (deferred — add after first boot):
#   1. codebase-memory-mcp — C11 MCP server, indexes codebases into a
#      knowledge graph. In nixpkgs as pkgs.codebase-memory-mcp (v0.8.1).
#      158 languages, sub-ms queries, SQLite-backed. (codegraph is the
#      queued replacement — swap decision tracked in aven agent-tooling.)
#   2. neuledge/context — CLI wrapped in agent-tools.nix (v1.3.3); hermes
#      runs the same package as an MCP server (hermes.nix `context`).
{ inputs, ... }:
let
  # One Exa MCP definition for both operating systems; a host adds its own
  # servers through `extra`.
  mcpContent =
    p: extra:
    builtins.toJSON {
      mcpServers = {
        exa = {
          url = "https://mcp.exa.ai/mcp?tools=web_search_exa,web_fetch_exa";
          headers = {
            "x-api-key" = p.exa-api-key;
          };
        };
      }
      // extra;
    };

  # Ponytail wiring shared by both operating systems. OWNER is `install`'s
  # ownership flags (`-o X -g Y`); CHOWNSPEC is the `user:group` form chown
  # needs (it has no -o/-g). NixOS activation runs where user names may not
  # resolve (numeric ids), darwin has names.
  ponytailActivation =
    pkgs: owner: chownSpec: home:
    let
      # Real file, not a store symlink: `/ponytail default <mode>` rewrites
      # config.json at runtime.
      seed = pkgs.writeText "ponytail-config.json" ''{"defaultMode":"full"}'';
    in
    ''
      install -d -m 0755 ${owner} ${home}/.pi
      install -d -m 0755 ${owner} ${home}/.pi/agent/extensions
      ln -sfn ${inputs.ponytail}/pi-extension ${home}/.pi/agent/extensions/ponytail
      chown -h ${chownSpec} ${home}/.pi/agent/extensions/ponytail
      install -d -m 0755 ${owner} ${home}/.config
      install -d -m 0755 ${owner} ${home}/.config/ponytail
      install -m 0644 ${owner} ${seed} ${home}/.config/ponytail/config.json
    '';
in
{
  flake = {
    nixosModules.pi =
      {
        config,
        pkgs,
        ...
      }:
      let
        p = config.sops.placeholder;
        # Numeric ids: activation runs in the initrd, where user names don't resolve
        johnUid = toString config.users.users.john.uid;
        usersGid = toString config.users.groups.users.gid;
        inherit (pkgs.stdenv.hostPlatform) system;
        prime-agent = inputs.llm-agents.packages.${system}.prime-agent;
      in
      {
        sops.templates."pi-auth.json" = {
          content = ''
            {"zai":{"type":"api_key","key":"${p.glm-api-key}"},"qwencloud":{"type":"api_key","key":"${p.qwencloud-api-key}"},"openrouter":{"type":"api_key","key":"${p.openrouter-api-key}"}}
          '';
          owner = "john";
        };

        # Exa web search for pi — native MCP (no extension code), same
        # hosted endpoint hermes consumes (mcp.exa.ai). Tool surface is
        # trimmed via the URL to the two lean tools; web_search_advanced_exa
        # (~1200 tokens of schema) is intentionally not requested — add it
        # to the URL if ever needed. Key is baked via sops (pi-auth.json
        # pattern) so it works in every launch context (herdr panes,
        # subagents, cron) without relying on login-shell env.
        sops.templates."pi-mcp.json" = {
          content = mcpContent p { };
          owner = "john";
        };

        system.activationScripts = {
          # pi's credential store takes a file lock on auth.json at its
          # RESOLVED location (symlinks followed) and rewrites it on
          # `pi auth login`; the MCP manager likewise rewrites mcp.json on
          # `pi mcp add`. Both must therefore be REAL, john-writable files —
          # never symlinked straight into /run/secrets/rendered, which is
          # root-owned: the lock create fails there and every auth read
          # reports invalid_state. The relay dir is tmpfs seeded from the
          # sops templates at each activation, so keys stay out of the nix
          # store and /persistent, and runtime edits are boot-ephemeral —
          # the sops templates are the source of truth.
          pi-auth = {
            deps = [ "setupSecrets" ];
            text = ''
              install -d -m 700 -o ${johnUid} -g ${usersGid} /run/pi-agent
              install -m 600 -o ${johnUid} -g ${usersGid} ${
                config.sops.templates."pi-auth.json".path
              } /run/pi-agent/auth.json
              install -m 600 -o ${johnUid} -g ${usersGid} ${
                config.sops.templates."pi-mcp.json".path
              } /run/pi-agent/mcp.json
              mkdir -p /home/john/.pi/agent
              ln -sfn /run/pi-agent/auth.json /home/john/.pi/agent/auth.json
              chown -h ${johnUid}:${usersGid} /home/john/.pi/agent/auth.json
              ln -sfn /run/pi-agent/mcp.json /home/john/.pi/agent/mcp.json
              chown -h ${johnUid}:${usersGid} /home/john/.pi/agent/mcp.json
            '';
          };

          # Declarative model defaults (vanilla pi settings). Without these, pi's
          # model-resolver walks its known-provider table and openrouter's default
          # (moonshotai/kimi-k2.6) wins on any host with both keys — seen live on
          # jehoel. Primary is qwen4-max via the QwenCloud token plan (custom
          # "qwencloud" provider in pi-models.json, symlinked below; it takes
          # images natively). glm-5.4 on the ZAI coding plan stays selectable
          # through /model; its entry is text-only on purpose: coding-plan
          # glm-5.4 accepts image payloads but receives them blank (verified
          # 2026-11-27; glm-5.3-flash reads the same fixtures fine) — on it,
          # images go through the vision-delegation skill (qwencloud qwen4-max).
          # Backup path: `pi-backup` (openrouter + deepseek/deepseek-v4.1-flash).
          #
          # settings.json is ALSO pi's user-preference store (theme, editor,
          # ctrl+s saves) — merge-update only the default keys, never clobber.
          pi-model-defaults.text = ''
            mkdir -p /home/john/.pi/agent
            ln -sfn /home/john/src/pantelleria/modules/features/pi-models.json /home/john/.pi/agent/models.json
            chown -h ${johnUid}:${usersGid} /home/john/.pi/agent/models.json
            ${pkgs.python3}/bin/python3 - <<'EOF'
            import json, os
            path = os.path.expanduser("/home/john/.pi/agent/settings.json")
            try:
                with open(path) as f:
                    settings = json.load(f)
            except (FileNotFoundError, json.JSONDecodeError):
                settings = {}
            settings["defaultProvider"] = "qwencloud"
            settings["defaultModel"] = "qwen4-max"
            with open(path, "w") as f:
                json.dump(settings, f, indent=2)
            EOF
            chown ${johnUid}:${usersGid} /home/john/.pi/agent/settings.json 2>/dev/null || true
          '';

          # Shared agent skills: pantelleria's skills/ tree is the cross-agent source
          # of truth (Hermes reads it via skills.external_dirs; see
          # pantelleria-modules "Shared Agent Skills Directory"). pi and
          # prime-agent discover it through the Agent Skills standard location
          # ~/.agents/skills (both scan it; project .agents/skills too). The
          # symlink is recreated at activation because /home/john is tmpfs.
          # Global agent instructions: modules/features/global-agents.md is the
          # cross-repo policy file (tool stack, memory tiers, workflow rules) —
          # deployed as pi's user-level AGENTS.md, which pi loads in every
          # working directory (repo-level AGENTS.md files layer on top, closer
          # file wins). Hermes gets the same stack via its SOUL.md (hermes.nix
          # documents."SOUL.md"). Symlink recreated at activation (/home/john
          # is tmpfs).
          pi-global-agents.text = ''
            ln -sfn /home/john/src/pantelleria/modules/features/global-agents.md /home/john/.pi/agent/AGENTS.md
            chown -h ${johnUid}:${usersGid} /home/john/.pi/agent/AGENTS.md
            # prime-agent is pi-based with its own agent dir (~/.prime/agent)
            # but the same AGENTS.md surface — share the policy file.
            mkdir -p /home/john/.prime/agent
            ln -sfn /home/john/src/pantelleria/modules/features/global-agents.md /home/john/.prime/agent/AGENTS.md
            chown -h ${johnUid}:${usersGid} /home/john/.prime/agent/AGENTS.md
          '';

          pi-agent-skills.text = ''
            mkdir -p /home/john/.agents
            ln -sfn /home/john/src/pantelleria/skills /home/john/.agents/skills
            # Tier-2 skill archive: same shape, NOT auto-loaded by any agent —
            # search-only via skill-archive/INDEX.md (see that skill).
            ln -sfn /home/john/src/skills-tmp/skill-archive /home/john/.agents/skill-archive
            chown ${johnUid}:${usersGid} /home/john/.agents
            chown -h ${johnUid}:${usersGid} /home/john/.agents/skills
            chown -h ${johnUid}:${usersGid} /home/john/.agents/skill-archive
          '';

          # Ponytail (github.com/DietrichGebert/ponytail; pinned flake
          # input): YAGNI ruleset injected into the prompt every turn.
          # Loaded via the personal extensions dir — pi auto-loads
          # subdirs with an index.js there, no settings.json entry or
          # trust prompt. The symlink targets the input's pi-extension/
          # because index.js requires ../hooks/* from the repo tree, so
          # copying just the two files would not work. Command skills are
          # vendored under skills/software-development/ (tier-1, shared
          # with Hermes). Default mode 'full' is upstream's default;
          # runtime mode changes persist to ~/.config/ponytail/config.json
          # (user-writable state, recreated per boot — XDG config is tmpfs).
          # Runtime mode overrides live until the next activation/boot resets
          # to the declared default: ~/.config is tmpfs.
          pi-ponytail.text =
            ponytailActivation pkgs "-o ${johnUid} -g ${usersGid}" "${johnUid}:${usersGid}"
              "/home/john";

          # pi-tracer (pi-extensions/pi-tracer in this repo): first-party
          # full-content OTLP/protobuf tracer for Phoenix. Loaded via the
          # personal extensions dir — pi
          # auto-loads subdirs with an index.ts entry, no settings.json
          # entry or trust prompt. Symlink targets the checkout (same
          # pattern as pi-global-agents above): /home/john is tmpfs, and a
          # broken/dirty checkout worst-case disables telemetry, not pi.
          # Only jehoel has an OTLP endpoint answering; on other hosts the
          # exporter degrades silently (bounded retries, then drop).
          # IMPERATIVE (one-time per host that ever installed the npm
          # package; jehoel done): remove
          # "npm:@thomas-fazzari/pi-otlp" from ~/.pi/agent/settings.json —
          # pi-tracer replaces it as the telemetry producer.
          pi-tracer.text = ''
            mkdir -p /home/john/.pi/agent/extensions
            ln -sfn /home/john/src/pantelleria/pi-extensions/pi-tracer /home/john/.pi/agent/extensions/pi-tracer
            chown -h ${johnUid}:${usersGid} /home/john/.pi/agent/extensions/pi-tracer
          '';
        };

        environment.systemPackages = [
          pkgs.pi-coding-agent
          prime-agent
          # Runtime for pi extensions (npm) and prime-agent (Node.js >= 22.8.0).
          # Declared here rather than relying on packages.nix's nodejs by
          # coincidence.
          pkgs.nodejs
          # Escape hatch for qwencloud outages: pi on the backup provider
          # (openrouter + deepseek/deepseek-v4.1-flash — the same pair as
          # hermes' fallback_model). Same pi, same config, one flag apart.
          (pkgs.writeShellApplication {
            name = "pi-backup";
            runtimeInputs = [ pkgs.pi-coding-agent ];
            text = builtins.readFile ../../scripts/pi-backup.sh;
          })
        ];

        # llm-agents.nix binary cache lives in nix-qol.nix.

        preservation.preserveAt."/persistent".users.john.directories = [
          ".pi"
          ".prime"
          ".context"
        ];
      };
    # darwin/work: Copilot only — pi's own /login github-copilot, with the
    # token in auth.json on a persistent home (no tmpfs relay, no provider
    # defaults: pi resolves its Copilot default). ponytail, the shared agent
    # instructions, and the Bitbucket MCP server; nothing here needs sops.
    # Exa (its key) is the pi-exa module, imported by the host once secrets
    # render there.
    #
    # IMPERATIVE (once, from the primary user's shell): pi → /login
    # github-copilot (device code, the GitHub account holding the Copilot
    # seat), `pi mcp login bitbucket` (browser sign-in with the Atlassian
    # account; the Bitbucket workspace must be linked to an Atlassian
    # organization), then `funes add pi`.
    darwinModules.pi =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      let
        user = config.system.primaryUser;
        home = config.system.primaryUserHome;
        agentDir = "${home}/.pi/agent";
        # Atlassian's hosted MCP server (streamable HTTP, OAuth): Bitbucket for
        # the agent. Its tokens live in pi's own store after
        # `/mcp login bitbucket`.
        bitbucketMcp.url = "https://mcp.atlassian.com/v2/mcp";
        mcpJson = pkgs.writeText "pi-mcp.json" (builtins.toJSON { mcpServers.bitbucket = bitbucketMcp; });
      in
      {
        # nix-darwin skips custom-named activationScripts; use extraActivation.
        # Seed mcp.json once (pi rewrites it on `pi mcp add`), link the global
        # AGENTS.md, then the ponytail activation.
        system.activationScripts.extraActivation.text = lib.mkAfter (
          ''
            install -d -m 0755 -o ${user} -g "$(id -gn ${user})" ${home}/.pi
            install -d -m 0755 -o ${user} -g "$(id -gn ${user})" ${agentDir}
            if [ ! -e ${agentDir}/mcp.json ]; then
              install -m 0600 -o ${user} -g "$(id -gn ${user})" ${mcpJson} ${agentDir}/mcp.json
            fi
            ln -sfn ${./global-agents.md} ${agentDir}/AGENTS.md
            chown -h ${user}: ${agentDir}/AGENTS.md
          ''
          + ponytailActivation pkgs "-o ${user} -g \"$(id -gn ${user})\"" "${user}:" home
        );

        environment.systemPackages = [
          pkgs.pi-coding-agent
          # Runtime for pi extensions (npm), as on NixOS.
          pkgs.nodejs
        ];
      };

    # darwin: Exa search for pi, keyed from sops — a separate module so the
    # base pi module carries no sops dependency; the host imports it once its
    # secrets render. Seeds the whole MCP config when absent, afterwards only
    # patches the Exa key in, so a rotated key reaches the host without
    # clobbering pi's own edits. Before the secrets render there is nothing to
    # do; the next switch does it.
    darwinModules.pi-exa =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      let
        user = config.system.primaryUser;
        home = config.system.primaryUserHome;
        agentDir = "${home}/.pi/agent";
        rendered = config.sops.templates."pi-mcp.json".path;
        target = "${agentDir}/mcp.json";
      in
      {
        sops.templates."pi-mcp.json" = {
          content = mcpContent config.sops.placeholder {
            bitbucket.url = "https://mcp.atlassian.com/v2/mcp";
          };
          owner = user;
          mode = "0600";
        };

        # nix-darwin skips custom-named activationScripts; use extraActivation.
        system.activationScripts.extraActivation.text = lib.mkAfter ''
          install -d -m 0755 -o ${user} -g "$(id -gn ${user})" ${home}/.pi
          install -d -m 0755 -o ${user} -g "$(id -gn ${user})" ${agentDir}
          rendered=${rendered}
          target=${target}
          key="$(${pkgs.jq}/bin/jq -r '.mcpServers.exa.headers."x-api-key"' "$rendered" 2>/dev/null)"
          if [ -n "$key" ]; then
            if [ ! -e "$target" ]; then
              install -m 0600 -o ${user} -g "$(id -gn ${user})" "$rendered" "$target"
            elif [ "$(${pkgs.jq}/bin/jq -r '.mcpServers.exa.headers."x-api-key"' "$target" 2>/dev/null)" != "$key" ]; then
              ${pkgs.jq}/bin/jq --arg k "$key" '.mcpServers.exa.headers."x-api-key" = $k' "$target" > "$target.new"
              install -m 0600 -o ${user} -g "$(id -gn ${user})" "$target.new" "$target"
              rm -f "$target.new"
            fi
          fi
        '';
      };
  };
}
