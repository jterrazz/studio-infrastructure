import { YAML } from "bun";
import { resolve } from "node:path";

export function approvedTools(rules: { allow: string }[]) {
  const names = new Set<string>();
  for (const { allow } of rules) {
    if (!allow.includes('"mcp-client-agents"')) continue;
    const match = allow.match(/mcp\.tool\.target == "([\w-]+)" && mcp\.tool\.name in (\[.*\])$/);
    if (!match) throw Error("Review the agent policy before comparing tools");
    for (const name of JSON.parse(match[2])) names.add(match[1] + "_" + name);
  }
  if (!names.size) throw Error("Missing agent policy");
  return names;
}

export function compare(actual: Set<string>, expected: Set<string>, exact: boolean) {
  const missing = [...expected].filter(name => !actual.has(name)).length;
  const unexpected = exact ? [...actual].filter(name => !expected.has(name)).length : 0;
  return { missing, unexpected };
}

if (import.meta.main) {
  const root = process.env.STUDIO_PROBER_ROOT;
  if (!root) throw Error("Set STUDIO_PROBER_ROOT to a trusted checkout");
  const { mcpProbe, resultOf } = await import(resolve(root, "src/application/checks/mcp-check.ts"));
  const read = async (path: string) => YAML.parse(await Bun.file(resolve(import.meta.dir, "..", path)).text());
  const manifest = await read("manifest.yaml");
  const config = await read("generated/config.yaml");
  const studio = config.mcp.endpoints.find(e => e.path === "/studio/mcp");
  const required = manifest.health.checks.find(c => c.name === "studio-tools").mcp.requiredTools;
  const approved = approvedTools(studio.policies.mcpAuthorization.rules);
  const url = new URL("https://agentgateway.internal.jterrazz.com/studio/mcp");
  for (const role of ["FOUNDER", "AGENTS"]) {
    const token = process.env["MCP_TOKEN_" + role];
    if (!token) throw Error("Missing client identity");
    const names = new Set<string>();
    const probe = mcpProbe({
      async request(req) {
        const response = await fetch(url, {
          headers: { ...req.headers, authorization: "Bearer " + token },
          redirect: "error", method: req.method, body: req.body, signal: req.signal,
        });
        const body = await response.text();
        if (req.body) {
          const rpc = JSON.parse(req.body);
          if (rpc.method === "tools/list") {
            const tools = resultOf(body, rpc.id)?.tools;
            if (Array.isArray(tools)) for (const tool of tools) names.add(tool.name);
          }
        }
        return { status: response.status, body, headers: Object.fromEntries(response.headers) };
      },
    });
    try {
      const result = await probe({
        endpoint: { hostname: url.hostname, port: 443 }, path: url.pathname,
        minTools: 1, requiredTools: required, type: "mcp",
      }, AbortSignal.timeout(25000));
      const agents = role === "AGENTS";
      const { missing, unexpected } = compare(names, agents ? approved : new Set(required), agents);
      const counts = Object.fromEntries(studio.targets.map(({ name }) => [
        name, [...names].filter(n => n.startsWith(name + "_")).length,
      ]));
      console.log(role, { total: names.size, counts, missing, unexpected, success: result.success });
      if (!result.success || missing || unexpected) process.exitCode = 1;
    } catch {
      console.error(role, "catalogue request failed");
      process.exitCode = 1;
    }
  }
}
