// GitHub's remote MCP server with one token linked for everyone (Erik's own
// account). Tools the server marks destructive ask for approval first.
import { defineApp, toolAnnotations, withApprovals } from "apps";
import { always } from "apps/operations/approval";
import { mcpRouter } from "apps/mcp";
import { github, headers, url } from "./provider.js";

export default defineApp({ app: { accounts: { github } } }, async ({ app, cache, signal }) => {
  const account = app.accounts.github;
  return {
    tools: withApprovals(
      await mcpRouter({ url, account, headers: headers(account), cache, ...(signal === undefined ? {} : { signal }) }),
      (tool) => (toolAnnotations(tool)?.destructiveHint === true ? always() : undefined),
    ),
  };
});
