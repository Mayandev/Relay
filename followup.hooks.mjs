import { mkdir, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

// A wake-up signal only. The client transcript determines whether a turn is complete.
export async function onResponse(_reply, ctx) {
  if (ctx?.kind === "subagent") return;
  const dir = join(homedir(), "Library", "Application Support", "FollowUp");
  await mkdir(dir, { recursive: true, mode: 0o700 });
  await writeFile(join(dir, "refresh"), String(Date.now()), { mode: 0o600 });
}
