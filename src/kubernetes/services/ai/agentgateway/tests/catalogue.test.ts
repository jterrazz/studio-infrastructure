import { expect, test } from "bun:test";
import { approvedTools, compare } from "./catalogue";

const client = 'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents"';
const allow = client + ' && mcp.tool.target == "test-one" && mcp.tool.name in ["read", "list"]';

test("an equal count can hide a missing tool and a broader grant", () => {
  const approved = approvedTools([{ allow }, { allow: allow.replace("agents", "founder").replace("read", "write") }]);
  expect(compare(new Set(["test-one_list", "test-one_write"]), approved, true))
    .toEqual({ missing: 1, unexpected: 1 });
  expect(compare(new Set([...approved, "other_read"]), approved, false))
    .toEqual({ missing: 0, unexpected: 0 });
  expect(compare(new Set(), approved, false)).toEqual({ missing: 2, unexpected: 0 });
});

test("unknown policy shapes require review", () => {
  expect(() => approvedTools([])).toThrow();
  expect(() => approvedTools([{ allow }, { allow: client }])).toThrow();
});

test("the approved list passes and one extra tool fails for agents only", () => {
  const approved = approvedTools([{ allow }]);
  const actual = new Set(["test-one_list", "test-one_read"]);
  expect(compare(actual, approved, true)).toEqual({ missing: 0, unexpected: 0 });
  actual.add("other_read");
  expect(compare(actual, approved, true)).toEqual({ missing: 0, unexpected: 1 });
  expect(compare(actual, approved, false)).toEqual({ missing: 0, unexpected: 0 });
});
