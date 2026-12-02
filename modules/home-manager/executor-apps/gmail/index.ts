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
  name: "Gmail",
  hosts: ["gmail.googleapis.com"],
  auth: {
    oauth: oauth2({
      discover: "https://accounts.google.com",
      scopes: ["https://www.googleapis.com/auth/gmail.modify"],
      authorizationParams: { access_type: "offline", prompt: "consent" },
    }),
  },
  async health({ account, fetch, signal }) {
    const response = await fetch("https://gmail.googleapis.com/gmail/v1/users/me/profile", {
      signal,
      headers: { Authorization: "Bearer " + account.fields.access_token },
    });
    const me = await decodeJson(response, object({ emailAddress: string() }));
    return { accountInfo: { externalId: me.emailAddress, email: me.emailAddress } };
  },
});

const requirements = { user: { accounts: { gmail: provider } } };
type QCtx = QueryContext<typeof requirements>;
type MCtx = MutationContext<typeof requirements>;

const API = "https://gmail.googleapis.com/gmail/v1/users/me";
const NL = String.fromCharCode(10);
const WS = new RegExp("[ " + String.fromCharCode(9, 10, 13) + "]+", "g");

async function gmail(ctx: any, path: string, params?: [string, string][], init?: { method?: string; body?: unknown }): Promise<any> {
  const qs = params && params.length > 0
    ? "?" + params.map(([k, v]) => encodeURIComponent(k) + "=" + encodeURIComponent(v)).join("&")
    : "";
  const response = await ctx.fetch(API + path + qs, {
    method: init?.method ?? "GET",
    headers: {
      Authorization: "Bearer " + ctx.user.accounts.gmail.fields.access_token,
      "content-type": "application/json",
      "user-agent": "executor-gmail",
    },
    body: init?.body === undefined ? undefined : JSON.stringify(init.body),
    signal: ctx.signal,
  });
  return await decodeJson(response, record(json()));
}

function decodeB64Url(data: string): string {
  const bin = atob(data.split("-").join("+").split("_").join("/"));
  const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
  return new TextDecoder().decode(bytes);
}

function headerMap(payload: any): Record<string, string> {
  const out: Record<string, string> = {};
  for (const h of payload?.headers ?? []) out[String(h.name).toLowerCase()] = String(h.value);
  return out;
}

function stripHtml(html: string): string {
  return html
    .replace(/<style[^>]*>[^]*?<[/]style>/gi, " ")
    .replace(/<script[^>]*>[^]*?<[/]script>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(WS, " ")
    .trim();
}

function walk(part: any, texts: string[], htmls: string[], attachments: any[]): void {
  if (!part) return;
  if (part.filename && part.body?.attachmentId) {
    attachments.push({ filename: part.filename, mimeType: part.mimeType, size: part.body.size, attachmentId: part.body.attachmentId });
  } else if (part.mimeType === "text/plain" && part.body?.data) {
    texts.push(decodeB64Url(part.body.data));
  } else if (part.mimeType === "text/html" && part.body?.data) {
    htmls.push(decodeB64Url(part.body.data));
  }
  for (const child of part.parts ?? []) walk(child, texts, htmls, attachments);
}

function shapeMessage(m: any, maxBodyChars: number): any {
  const h = headerMap(m.payload);
  const texts: string[] = [];
  const htmls: string[] = [];
  const attachments: any[] = [];
  walk(m.payload, texts, htmls, attachments);
  let body = texts.length > 0 ? texts.join(NL) : htmls.map(stripHtml).join(NL);
  const truncated = body.length > maxBodyChars;
  if (truncated) body = body.slice(0, maxBodyChars);
  return {
    id: m.id,
    threadId: m.threadId,
    labelIds: m.labelIds ?? [],
    date: h["date"] ?? null,
    from: h["from"] ?? null,
    to: h["to"] ?? null,
    cc: h["cc"] ?? null,
    subject: h["subject"] ?? null,
    snippet: m.snippet ?? "",
    body,
    bodyTruncated: truncated,
    attachments,
    hasListUnsubscribe: h["list-unsubscribe"] !== undefined,
  };
}

const MetaParams: [string, string][] = [
  ["format", "metadata"],
  ["metadataHeaders", "From"],
  ["metadataHeaders", "To"],
  ["metadataHeaders", "Subject"],
  ["metadataHeaders", "Date"],
  ["metadataHeaders", "List-Unsubscribe"],
];

async function labelIdsFor(ctx: any, values: string[]): Promise<string[]> {
  if (values.length === 0) return [];
  const labels = (await gmail(ctx, "/labels")).labels ?? [];
  const byName: Record<string, string> = {};
  const ids = new Set<string>();
  for (const l of labels) {
    byName[String(l.name).toLowerCase()] = l.id;
    ids.add(l.id);
  }
  return values.map((v) => {
    if (ids.has(v)) return v;
    const id = byName[v.toLowerCase()];
    if (!id) throw new Error("Unknown label: " + v + ". Use listLabels for names and ids.");
    return id;
  });
}

const searchThreads = query(
  {
    description:
      "Search Gmail threads with Gmail search syntax (from:, to:, subject:, is:unread, label:, newer_than:2d, has:attachment, in:inbox ...). Returns one summary per thread (subject, sender, date, snippet, labels, message count) plus nextPageToken.",
    input: object({
      q: string().default(""),
      maxResults: number().default(15),
      pageToken: string().optional(),
      labelIds: array(string()).optional(),
      includeSpamTrash: boolean().optional(),
    }),
  },
  async (ctx: QCtx, input) => {
    const params: [string, string][] = [["maxResults", String(Math.min(Math.max(input.maxResults, 1), 30))]];
    if (input.q) params.push(["q", input.q]);
    if (input.pageToken) params.push(["pageToken", input.pageToken]);
    if (input.includeSpamTrash) params.push(["includeSpamTrash", "true"]);
    for (const l of input.labelIds ?? []) params.push(["labelIds", l]);
    const list = await gmail(ctx, "/threads", params);
    const threads: any[] = list.threads ?? [];
    const summaries = await Promise.all(
      threads.map(async (t) => {
        const full = await gmail(ctx, "/threads/" + encodeURIComponent(t.id), MetaParams);
        const msgs: any[] = full.messages ?? [];
        const last = msgs[msgs.length - 1];
        const first = msgs[0];
        const hf = headerMap(first?.payload);
        const hl = headerMap(last?.payload);
        const labels = new Set<string>();
        for (const m of msgs) for (const l of m.labelIds ?? []) labels.add(l);
        return {
          threadId: t.id,
          subject: hf["subject"] ?? null,
          from: hl["from"] ?? null,
          lastDate: hl["date"] ?? null,
          messageCount: msgs.length,
          snippet: last?.snippet ?? t.snippet ?? "",
          labelIds: Array.from(labels),
          unread: labels.has("UNREAD"),
          hasListUnsubscribe: msgs.some((m) => headerMap(m.payload)["list-unsubscribe"] !== undefined),
        };
      }),
    );
    return { threads: summaries, nextPageToken: list.nextPageToken ?? null, resultSizeEstimate: list.resultSizeEstimate ?? null };
  },
);

const getThread = query(
  {
    description:
      "Read a whole Gmail thread: every message with sender, recipients, date, subject, labels, plain-text body (HTML is stripped to text) and attachment list. Bodies are cut at maxBodyChars each.",
    input: object({ threadId: string(), maxBodyChars: number().default(8000) }),
  },
  async (ctx: QCtx, input) => {
    const t = await gmail(ctx, "/threads/" + encodeURIComponent(input.threadId), [["format", "full"]]);
    return { threadId: t.id, messages: (t.messages ?? []).map((m: any) => shapeMessage(m, input.maxBodyChars)) };
  },
);

const getMessage = query(
  {
    description: "Read one Gmail message by id (same shape as the messages of getThread).",
    input: object({ messageId: string(), maxBodyChars: number().default(8000) }),
  },
  async (ctx: QCtx, input) => {
    const m = await gmail(ctx, "/messages/" + encodeURIComponent(input.messageId), [["format", "full"]]);
    return shapeMessage(m, input.maxBodyChars);
  },
);

const listLabels = query(
  { description: "List all Gmail labels (system and user) with id, name, type and message/thread counts.", input: object({}) },
  async (ctx: QCtx) => {
    const list = (await gmail(ctx, "/labels")).labels ?? [];
    return await Promise.all(
      list.map(async (l: any) => {
        const d = await gmail(ctx, "/labels/" + encodeURIComponent(l.id));
        return {
          id: d.id,
          name: d.name,
          type: d.type,
          messagesTotal: d.messagesTotal ?? null,
          messagesUnread: d.messagesUnread ?? null,
          threadsTotal: d.threadsTotal ?? null,
          threadsUnread: d.threadsUnread ?? null,
        };
      }),
    );
  },
);

const unsubscribeInfo = query(
  {
    description:
      "Read the List-Unsubscribe and List-Unsubscribe-Post headers of a message and return the unsubscribe options (https links, mailto addresses, whether RFC 8058 one-click is supported). Read-only: it never unsubscribes. Open the link or ask Erik before acting on it.",
    input: object({ messageId: string() }),
  },
  async (ctx: QCtx, input) => {
    const m = await gmail(ctx, "/messages/" + encodeURIComponent(input.messageId), [
      ["format", "metadata"],
      ["metadataHeaders", "From"],
      ["metadataHeaders", "Subject"],
      ["metadataHeaders", "List-Unsubscribe"],
      ["metadataHeaders", "List-Unsubscribe-Post"],
    ]);
    const h = headerMap(m.payload);
    const raw = h["list-unsubscribe"] ?? "";
    const entries = raw.split(",").map((s) => s.trim()).filter((s) => s.startsWith("<") && s.endsWith(">")).map((s) => s.slice(1, -1));
    const post = h["list-unsubscribe-post"] ?? "";
    return {
      from: h["from"] ?? null,
      subject: h["subject"] ?? null,
      https: entries.filter((u) => u.startsWith("https://") || u.startsWith("http://")),
      mailto: entries.filter((u) => u.startsWith("mailto:")),
      oneClick: post.toLowerCase().includes("list-unsubscribe=one-click"),
      rawHeader: raw || null,
    };
  },
);

const modifyLabels = mutation(
  {
    description:
      "Add and/or remove labels on a thread (threadId) or a single message (messageId). Labels may be ids or names (INBOX, UNREAD, STARRED, IMPORTANT, or a user label name). Reversible. Marking read = remove UNREAD.",
    input: object({
      threadId: string().optional(),
      messageId: string().optional(),
      add: array(string()).optional(),
      remove: array(string()).optional(),
    }),
  },
  async (ctx: MCtx, input) => {
    if ((input.threadId === undefined) === (input.messageId === undefined)) throw new Error("Pass exactly one of threadId or messageId.");
    const addLabelIds = await labelIdsFor(ctx, input.add ?? []);
    const removeLabelIds = await labelIdsFor(ctx, input.remove ?? []);
    const path = input.threadId !== undefined
      ? "/threads/" + encodeURIComponent(input.threadId) + "/modify"
      : "/messages/" + encodeURIComponent(input.messageId as string) + "/modify";
    const r = await gmail(ctx, path, undefined, { method: "POST", body: { addLabelIds, removeLabelIds } });
    return { id: r.id, labelIds: r.labelIds ?? null, addLabelIds, removeLabelIds };
  },
);

const archive = mutation(
  {
    description: "Archive threads (remove the INBOX label). Reversible with modifyLabels add INBOX. Takes up to 50 thread ids.",
    input: object({ threadIds: array(string()) }),
  },
  async (ctx: MCtx, input) => {
    if (input.threadIds.length > 50) throw new Error("At most 50 threads per call.");
    const results = await Promise.all(
      input.threadIds.map(async (id) => {
        await gmail(ctx, "/threads/" + encodeURIComponent(id) + "/modify", undefined, { method: "POST", body: { removeLabelIds: ["INBOX"] } });
        return id;
      }),
    );
    return { archived: results };
  },
);

const instructions = [
  "Erik's personal Gmail (ef.pro454@gmail.com). Scope is gmail.modify (Google's token can technically also send and trash): this app deliberately has NO tools to send, reply, forward, trash or delete. Do not add them without an approval policy and Erik's OK each time.",
  "Start with searchThreads (Gmail search syntax, e.g. 'is:unread in:inbox newer_than:2d'), then getThread for the full text.",
  "Labels can be passed by name or id. Archive = remove INBOX. Mark read = remove UNREAD.",
  "unsubscribeInfo only reads the List-Unsubscribe header. Do not unsubscribe or open links without Erik's OK, and never send mail.",
].join(NL);

export default defineApp(requirements, {
  tools: router(
    { searchThreads, getThread, getMessage, listLabels, unsubscribeInfo, modifyLabels, archive },
    { title: "Gmail", description: "Search, read, label and archive Erik's personal Gmail.", instructions },
  ),
});
