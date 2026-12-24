# =============================================================================
# act.nix — Local GitHub Actions Runner Integration
# =============================================================================
# Purpose: Integrates `nektos/act` so workflows can be tested locally before
#          pushing to GitHub.  Exposes both the raw `act` binary and a
#          project-specific `act-verify` convenience wrapper.
#
# Usage:
#   nix run .#act -- -j static -W .github/workflows/ci.yml
#   nix run .#act-verify                # runs every ci.yml job
#   nix run .#act-verify -- static      # run one ci.yml job (static|flake|tests|ci)
#
# Also available in the default devShell (via direnv / nix develop).
# =============================================================================
#
# NOTE: --bind is used by default to work around Docker 27+ security hardening
# that rejects docker cp relative paths with "path escapes from parent".
# The ubuntu-latest image is pinned to act-fixed:latest which replaces the
# /var/run symlink with a real directory to avoid "mkdirat var/run: file exists".
# Run `just act-image` to build the fixed image. See GOTCHAS.md for details.

{ ... }: {
  perSystem = { pkgs, ... }:
    let
      act-verify = pkgs.writeShellApplication {
        name = "act-verify";
        runtimeInputs = [ pkgs.act ];
        text = ''
          set -euo pipefail

          WORKFLOW=".github/workflows/ci.yml"

          show_help() {
            cat <<EOF
          act-verify — Run the repo CI workflow locally with act

          Usage: act-verify [JOB] [EXTRA_ACT_ARGS...]

          Jobs (from ci.yml):
            static   Lint workflows (actionlint) + check Nix formatting
            flake    Check flake metadata + evaluate every NixOS host (needs static)
            tests    Run the nixtest suites (needs static)
            ci       Aggregate status check (needs static, flake, tests)

          With no JOB, every ci.yml job runs. Act flags (--dry-run, -v, …) are
          passed through when given as the first argument.

          Examples:
            act-verify                          # all ci.yml jobs
            act-verify static                   # single job
            act-verify -- --dry-run             # pass extra args to act
            act-verify flake -- --dry-run
          EOF
          }

          # Parse arguments
          JOB="''${1:-}"

          case "$JOB" in
            --help|-h)
              show_help
              exit 0
              ;;
            static|flake|tests|ci)
              shift
              if [ "''${1:-}" = "--" ]; then shift; fi
              echo "==> Running act for job: $JOB"
              echo "    Workflow: $WORKFLOW"
              echo ""
              exec act --bind -P ubuntu-latest=act-fixed:latest --action-offline-mode -j "$JOB" -W "$WORKFLOW" "$@"
              ;;
            -*)
              # A bare `--` separates the job from act flags; drop it.
              if [ "$JOB" = "--" ]; then shift; fi
              echo "==> Running act for workflow: $WORKFLOW (with flags)"
              exec act --bind -P ubuntu-latest=act-fixed:latest --action-offline-mode -W "$WORKFLOW" "$@"
              ;;
            "")
              echo "==> Running act for workflow: $WORKFLOW (all jobs)"
              exec act --bind -P ubuntu-latest=act-fixed:latest --action-offline-mode -W "$WORKFLOW"
              ;;
            *)
              echo "Unknown job: $JOB"
              show_help
              exit 1
              ;;
          esac
        '';
      };

      act-wrapper = pkgs.writeShellApplication {
        name = "act";
        runtimeInputs = [ pkgs.act ];
        text = ''
          set -euo pipefail
          # Check if the fixed image exists; warn if not
          if ! docker image inspect act-fixed:latest >/dev/null 2>&1; then
            echo "Warning: act-fixed:latest image not found." >&2
            echo "  Run 'just act-image' to build it." >&2
            echo "  Falling back to default ubuntu-latest image (may fail with Docker 29+)." >&2
          fi
          exec act --bind "$@"
        '';
      };
    in
    {
      packages = {
        act = pkgs.act;
        act-verify = act-verify;
      };

      apps = {
        act = {
          type = "app";
          program = "${act-wrapper}/bin/act";
          meta.description = "Run GitHub Actions workflows locally with nektos/act (--bind enabled by default)";
        };
        act-verify = {
          type = "app";
          program = "${act-verify}/bin/act-verify";
          meta.description = "Run the ci.yml GitHub Actions workflow via act";
        };
      };
    };
}
