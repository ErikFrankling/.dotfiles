import {
  decodeJson,
  defineApp,
  defineProvider,
  json,
  number,
  oauth2,
  object,
  query,
  mutation,
  record,
  router,
  string,
  array,
  boolean,
  type QueryContext,
  type MutationContext,
} from "apps";

const provider = defineProvider({
  name: "KTH Microsoft 365",
  hosts: ["graph.microsoft.com"],
  auth: {
    oauth: oauth2({
      discover: "https://login.microsoftonline.com/organizations/v2.0",
      scopes: ["https://graph.microsoft.com/Mail.ReadWrite", "offline_access"],
    }),
  },
  async health({ account, fetch, signal }) {
    const response = await fetch("https://graph.microsoft.com/v1.0/me?$select=id,displayName,mail,userPrincipalName", {
      signal,
      headers: { Authorization: "Bearer " + account.fields.access_token },
    });
    const me = await decodeJson(response, record(json()));
    const mail = typeof me.mail === "string" && me.mail !== "" ? me.mail : typeof me.userPrincipalName === "string" ? me.userPrincipalName : undefined;
    return { accountInfo: { externalId: String(me.id), ...(mail === undefined ? {} : { email: mail }) } };
  },
});

const requirements = { user: { accounts: { kth: provider } } };
type QCtx = QueryContext<typeof requirements>;
type MCtx = MutationContext<typeof requirements>;

const API = "https://graph.microsoft.com/v1.0/me";
const SELECT = "id,conversationId,subject,from,toRecipients,receivedDateTime,isRead,hasAttachments,bodyPreview,parentFolderId,webLink,categories";

async function graph(ctx: any, path: string, init?: { method?: string; body?: unknown }): Promise<any> {
  const response = await ctx.fetch(API + path, {
    method: init?.method ?? "GET",
    headers: {
      Authorization: "Bearer " + ctx.user.accounts.kth.fields.access_token,
      "content-type": "application/json",
      "user-agent": "executor-kth-mail",
    },
    body: init?.body === undefined ? undefined : JSON.stringify(init.body),
    signal: ctx.signal,
  });
  return await decodeJson(response, record(json()));
}

function brief(m: any): any {
  return {
    id: m.id,
    conversationId: m.conversationId,
    subject: m.subject ?? null,
    from: m.from?.emailAddress ? (m.from.emailAddress.name ?? "") + " <" + (m.from.emailAddress.address ?? "") + ">" : null,
    received: m.receivedDateTime ?? null,
    isRead: m.isRead ?? null,
    hasAttachments: m.hasAttachments ?? null,
    preview: m.bodyPreview ?? "",
    folderId: m.parentFolderId ?? null,
    categories: m.categories ?? [],
    webLink: m.webLink ?? null,
  };
}

const searchMessages = query(
  {
    description:
      "Search KTH mail. 'search' uses Graph $search (KQL-style: from:name, subject:text, or free text) over the whole mailbox or one folder. Without 'search' returns the newest messages. Folder may be a well-known name (inbox, archive, sentitems, drafts, deleteditems) or a folder id.",
    input: object({
      search: string().optional(),
      folder: string().optional(),
      top: number().default(15),
      unreadOnly: boolean().optional(),
    }),
  },
  async (ctx: QCtx, input) => {
    const base = input.folder ? "/mailFolders/" + encodeURIComponent(input.folder) + "/messages" : "/messages";
    const parts = ["$top=" + Math.min(Math.max(input.top, 1), 30), "$select=" + SELECT];
    if (input.search) parts.push("$search=" + encodeURIComponent('"' + input.search.split('"').join("") + '"'));
    else parts.push("$orderby=" + encodeURIComponent("receivedDateTime desc"));
    if (input.unreadOnly && !input.search) parts.push("$filter=" + encodeURIComponent("isRead eq false"));
    const r = await graph(ctx, base + "?" + parts.join("&"));
    return { messages: (r.value ?? []).map(brief), nextLink: r["@odata.nextLink"] ?? null };
  },
);

const getMessage = query(
  {
    description: "Read one KTH message in full: headers, plain-text body (HTML converted by Graph), attachment list.",
    input: object({ messageId: string() }),
  },
  async (ctx: QCtx, input) => {
    const id = encodeURIComponent(input.messageId);
    const m = await graph(ctx, "/messages/" + id + "?$select=" + SELECT + ",body,ccRecipients,internetMessageHeaders");
    let attachments: any[] = [];
    if (m.hasAttachments) {
      const a = await graph(ctx, "/messages/" + id + "/attachments?$select=id,name,contentType,size");
      attachments = a.value ?? [];
    }
    const bodyText = m.body?.contentType === "html"
      ? String(m.body.content ?? "").replace(/<style[^>]*>[^]*?<[/]style>/gi, " ").replace(/<[^>]+>/g, " ").replace(new RegExp("[ " + String.fromCharCode(9, 10, 13) + "]+", "g"), " ").trim()
      : String(m.body?.content ?? "");
    const headers: Record<string, string> = {};
    for (const h of m.internetMessageHeaders ?? []) headers[String(h.name).toLowerCase()] = String(h.value);
    return {
      ...brief(m),
      to: (m.toRecipients ?? []).map((r: any) => r.emailAddress?.address),
      cc: (m.ccRecipients ?? []).map((r: any) => r.emailAddress?.address),
      body: bodyText.slice(0, 12000),
      attachments,
      listUnsubscribe: headers["list-unsubscribe"] ?? null,
    };
  },
);

const listFolders = query(
  { description: "List KTH mail folders with id, name, unread and total counts.", input: object({}) },
  async (ctx: QCtx) => {
    const r = await graph(ctx, "/mailFolders?$top=100&$select=id,displayName,unreadItemCount,totalItemCount");
    return (r.value ?? []).map((f: any) => ({ id: f.id, name: f.displayName, unread: f.unreadItemCount, total: f.totalItemCount }));
  },
);

const markRead = mutation(
  { description: "Mark a KTH message read or unread.", input: object({ messageId: string(), isRead: boolean().default(true) }) },
  async (ctx: MCtx, input) => {
    const r = await graph(ctx, "/messages/" + encodeURIComponent(input.messageId), { method: "PATCH", body: { isRead: input.isRead } });
    return { id: r.id, isRead: r.isRead };
  },
);

const archive = mutation(
  { description: "Move KTH messages to the Archive folder (up to 50). Reversible with moveMessage to inbox.", input: object({ messageIds: array(string()) }) },
  async (ctx: MCtx, input) => {
    if (input.messageIds.length > 50) throw new Error("At most 50 messages per call.");
    const moved = await Promise.all(
      input.messageIds.map(async (id) => {
        const r = await graph(ctx, "/messages/" + encodeURIComponent(id) + "/move", { method: "POST", body: { destinationId: "archive" } });
        return r.id;
      }),
    );
    return { moved };
  },
);

const moveMessage = mutation(
  { description: "Move one KTH message to a folder (well-known name such as inbox, archive, or a folder id).", input: object({ messageId: string(), destination: string() }) },
  async (ctx: MCtx, input) => {
    const r = await graph(ctx, "/messages/" + encodeURIComponent(input.messageId) + "/move", { method: "POST", body: { destinationId: input.destination } });
    return { id: r.id, folderId: r.parentFolderId ?? null };
  },
);

const instructions = [
  "Erik's KTH student mail (Microsoft 365, read and organise only). Scope Mail.ReadWrite: it can read, mark read, and move. This app has no tools to send, reply, forward or delete, and must not gain them without Erik's approval each time.",
  "Neptune work mail and Teams are not part of this app.",
].join(String.fromCharCode(10));

export default defineApp(requirements, {
  tools: router(
    { searchMessages, getMessage, listFolders, markRead, archive, moveMessage },
    { title: "KTH Mail", description: "Read and organise Erik's KTH Microsoft 365 mail.", instructions },
  ),
});
