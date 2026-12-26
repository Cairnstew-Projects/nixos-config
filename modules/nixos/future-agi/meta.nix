{
  name = "future-agi";
  description = "Future AGI Standalone — self-hosted LLM observability, evals, simulation and LLM gateway (app + Postgres + ClickHouse)";
  category = "services";
  tags = [ "future-agi" "observability" "evals" "llm" "gateway" "mcp" "containers" ];
  provides = [ "my.services.future-agi" ];
  expects = [ "my.services.proxy" "virtualisation.docker" ];
  complexity = "complex";
  tested = true;
  maintainer = "seanc";
  homepage = "https://docs.futureagi.com/docs/self-hosting";
  upstream = {
    repo = "github:future-agi/future-agi";
    mode = "input";
  };
}
