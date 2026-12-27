# Model-id routing for my.programs.opencode.
#
# One place owns the rewrite from a configured direct model id to the Future
# AGI gateway id, so the default/agent/title models (config.nix) and the
# usage-aware fallback chains (fallback.nix) stay in lockstep.
{ cfg }:
let
  route = m:
    if m == null || !cfg.futureAgiRoute.enable then m
    else cfg.futureAgiRoute.modelMap.${m} or m;
in
{
  model = route;

  chain = chain:
    map (e: if e.model != null then e // { model = route e.model; } else e) chain;
}
