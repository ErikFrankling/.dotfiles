import { defineProvider, object, secrets, string } from "apps";
import { mcpHealth } from "apps/mcp";

export const url = "https://api.githubcopilot.com/mcp/";
export const headers = (account: { fields: { token: string } }) => ({
  Authorization: `Bearer ${account.fields.token}`,
});

export const github = defineProvider({
  name: "GitHub",
  hosts: ["api.githubcopilot.com"],
  auth: {
    token: secrets({
      label: "GitHub token (classic or fine-grained PAT, or `gh auth token`)",
      fields: object({ token: string({ minLength: 20 }) }),
    }),
  },
  health: (check) => mcpHealth(check, { url, headers: headers(check.account) }),
});
