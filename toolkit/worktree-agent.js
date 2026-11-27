
// Added by herdr-toolkit's installer (scripts/install.sh, patch_worktree; source:
// toolkit/worktree-agent.js). With agent.worktree on in toolkit.json, a new worktree's
// space starts an agent instead of a shell: the space's own command (agent.spaces, or the
// link of a space in the same repository's main checkout), else the agent.prefer agent.
// Same rule as spaceAgent() in toolkit-panel/lib.js.
async function toolkitAgent(spaceId, main, on) {
  let c;
  try { c = JSON.parse((await readTextFile(`${appHome()}/toolkit.json`)) ?? "{}").agent ?? {}; } catch { return undefined; }
  if (!c.worktree) return undefined;
  const links = c.spaces ?? {};
  const inRepo = (f) => (f = f?.replace(/\/+$/, "")) && (f === main || f.startsWith(`${main}/`));
  // A space's folder is where it was made (often ~): its terminals' live folders count too.
  const folders = (s) => [s?.folder, ...panes().filter((p) => s?.tabs?.some((t) => t.id === p.tab)).map((p) => p.cwd)];
  const id = links[spaceId] ? spaceId : Object.keys(links).find((k) => folders(spaces().find((s) => s.id === k)).some(inRepo));
  if (id) return ["/bin/zsh", "-lic", `${links[id]} "$@"`, "zsh"];  // "$@": Herdr appends a task to argv
  const list = await knownAgents({ on }).catch(() => []);
  const prefer = c.prefer ?? "claude";
  return ((prefer ? list.find((a) => a.installed && a.key === prefer) : null) ?? list.find((a) => a.installed))?.run;
}
