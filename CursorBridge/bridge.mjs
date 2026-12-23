import { readFileSync, writeFileSync } from "node:fs"
import { execFileSync } from "node:child_process"
import { CursorAuthPlugin } from "./index.mjs"

// One request per process. Only the parent receives the result on stdout.
async function handle({ action, auth, chat }) {
  const plugin = await CursorAuthPlugin({ magpie: { option: () => false } })
  if (action === "browser" || action === "cli") {
    const method = plugin.auth.methods[action === "browser" ? 0 : 1]
    const signIn = await method.authorize()
    if (action === "browser") {
      const url = new URL(signIn.url)
      if (url.origin !== "https://cursor.com" || url.pathname !== "/loginDeepControl") throw Error()
      execFileSync("/usr/bin/open", [url.href], { stdio: "ignore" })
    }
    const result = await signIn.callback()
    if (result.type !== "success") return { error: "auth" }
    return { auth: { type: "oauth", access: result.access, expires: result.expires,
      refresh: action === "cli" ? "cursor-agent" : "none" } }
  }
  if (!auth) return { error: "auth" }
  if (action === "models") {
    const models = await plugin.provider.models({}, { auth })
    return { models: Object.keys(models) }
  }
  if (action !== "generate") throw Error()
  const client = await plugin.auth.loader(async () => auth)
  const response = await client.fetch("https://cursor.com/v1/chat/completions", {
    body: JSON.stringify(chat), signal: AbortSignal.timeout(180000)
  })
  if (!response.ok) return { error: response.status === 401 ? "auth" : "request" }
  const result = await response.json()
  return { text: result.choices[0].message.content }
}

try {
  const result = await handle(JSON.parse(readFileSync(0, "utf8")))
  writeFileSync(1, JSON.stringify(result))
} catch (error) {
  writeFileSync(1, JSON.stringify({ error: error.status === 401 ? "auth" : "request" }))
}
process.exit(0)
