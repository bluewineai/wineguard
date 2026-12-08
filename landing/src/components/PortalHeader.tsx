"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { Building2, Check, ChevronDown, Copy, Download, LogOut, Plus, Terminal, User, X } from "lucide-react";
import { apiFetch, readApiError, ReleaseManifest } from "@/lib/api";
import { useWorkspace } from "@/components/WorkspaceProvider";

function toSlug(name: string): string {
  return name
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 40);
}

export function PortalHeader() {
  const pathname = usePathname();
  const {
    workspaces,
    activeWorkspace,
    setActiveWorkspaceId,
    authenticated,
    loading,
    user,
    createOrganizationWorkspace,
    logout,
  } = useWorkspace();

  const [menuOpen, setMenuOpen] = useState(false);
  const [createOpen, setCreateOpen] = useState(false);
  const [orgName, setOrgName] = useState("");
  const [orgSlug, setOrgSlug] = useState("");
  const [slugTouched, setSlugTouched] = useState(false);
  const [ssoDomain, setSsoDomain] = useState("");
  const [creating, setCreating] = useState(false);
  const [createErr, setCreateErr] = useState("");
  const [downloadOpen, setDownloadOpen] = useState(false);
  const [release, setRelease] = useState<ReleaseManifest | null>(null);
  const [releaseLoading, setReleaseLoading] = useState(false);
  const [releaseErr, setReleaseErr] = useState("");
  const [copiedId, setCopiedId] = useState<string | null>(null);

  useEffect(() => {
    if (!downloadOpen || release) return;
    let cancelled = false;
    async function loadManifest() {
      setReleaseLoading(true);
      setReleaseErr("");
      try {
        const res = await apiFetch("/v1/releases/latest");
        if (!res.ok) {
          throw new Error(await readApiError(res));
        }
        const data = (await res.json()) as ReleaseManifest;
        if (!cancelled) setRelease(data);
      } catch (err) {
        if (!cancelled) {
          setReleaseErr(err instanceof Error ? err.message : "Failed loading release manifest");
        }
      } finally {
        if (!cancelled) setReleaseLoading(false);
      }
    }
    loadManifest();
    return () => {
      cancelled = true;
    };
  }, [downloadOpen, release]);

  function copySnippet(key: string, text: string) {
    navigator.clipboard.writeText(text);
    setCopiedId(key);
    setTimeout(() => setCopiedId(null), 1500);
  }

  const personalWS = workspaces.filter((w) => w.kind === "personal");
  const orgWorkspaces = workspaces.filter((w) => w.kind === "organization");

  async function handleCreateOrg(e: React.FormEvent) {
    e.preventDefault();
    if (!orgName.trim()) return;
    setCreating(true);
    setCreateErr("");
    try {
      await createOrganizationWorkspace({
        name: orgName.trim(),
        slug: (orgSlug.trim() || toSlug(orgName)) || undefined,
        sso_domain: ssoDomain.trim() || undefined,
      });
      setOrgName("");
      setOrgSlug("");
      setSlugTouched(false);
      setSsoDomain("");
      setCreateOpen(false);
      setMenuOpen(false);
    } catch (err) {
      setCreateErr(err instanceof Error ? err.message : "Failed to create workspace");
    } finally {
      setCreating(false);
    }
  }

  return (
    <>
      <header className="sticky top-0 z-40 border-b border-[#3f3f46]/50 bg-[#2d2d2d]/95 backdrop-blur-md">
        <div className="mx-auto flex max-w-7xl items-center justify-between gap-4 px-5 py-3.5 sm:px-8">
          <div className="flex min-w-0 items-center gap-3.5">
            <Link
              href="/"
              className="font-display-wg text-lg font-semibold tracking-[-0.03em] text-[#eff3ff] shrink-0"
            >
              Wineguard
            </Link>

            {authenticated && workspaces.length > 0 && (
              <div className="relative">
                <button
                  type="button"
                  onClick={() => setMenuOpen((v) => !v)}
                  className="inline-flex h-9 items-center gap-2 rounded-lg border border-[#27272a] bg-[#111113] px-3 text-xs text-[#eff3ff] hover:border-zinc-600"
                >
                  {activeWorkspace?.kind === "organization" ? (
                    <Building2 className="h-3.5 w-3.5 text-[#c65d24]" />
                  ) : (
                    <User className="h-3.5 w-3.5 text-[#eff3ff]" />
                  )}
                  <span className="max-w-[130px] truncate font-medium">
                    {activeWorkspace?.name || "Workspace"}
                  </span>
                  <span
                    className={`rounded px-1.5 py-0.5 font-mono text-[10px] uppercase ${
                      activeWorkspace?.kind === "organization"
                        ? "bg-[#c65d24]/15 text-[#f1b28e]"
                        : "bg-[#2d2d2d] text-[#eff3ff]"
                    }`}
                  >
                    {activeWorkspace?.kind === "organization" ? "Organization" : "Personal"}
                  </span>
                  {activeWorkspace?.role && (
                    <span className="hidden sm:inline rounded bg-zinc-800/90 px-1.5 py-0.5 font-mono text-[10px] uppercase text-zinc-300">
                      {activeWorkspace.role}
                    </span>
                  )}
                  <span className="rounded bg-zinc-800 px-1.5 py-0.5 font-mono text-[10px] uppercase text-zinc-400">
                    {activeWorkspace?.plan_tier || "free"}
                  </span>
                  <ChevronDown className="h-3.5 w-3.5 text-zinc-500" />
                </button>

                {menuOpen && (
                  <>
                    <div className="fixed inset-0 z-40" onClick={() => setMenuOpen(false)} />
                    <div className="absolute left-0 z-50 mt-2 w-80 overflow-hidden rounded-lg border border-zinc-800 bg-[#111113] shadow-2xl">
                      {personalWS.length > 0 && (
                        <div className="border-b border-zinc-800/80 p-2">
                          <div className="px-2 py-1 font-mono text-[10px] uppercase tracking-wider text-zinc-500">
                            Personal Workspace
                          </div>
                          {personalWS.map((ws) => {
                            const selected = ws.id === activeWorkspace?.id;
                            return (
                              <button
                                key={ws.id}
                                type="button"
                                onClick={() => {
                                  setActiveWorkspaceId(ws.id);
                                  setMenuOpen(false);
                                }}
                                className={`flex w-full items-center justify-between rounded px-2 py-1.5 text-left text-xs ${
                                  selected ? "bg-zinc-800/80 text-white" : "text-zinc-300 hover:bg-zinc-900"
                                }`}
                              >
                                <span className="flex items-center gap-2 truncate">
                                  <User className="h-3.5 w-3.5 shrink-0 text-[#eff3ff]" />
                                  <span className="truncate">{ws.name}</span>
                                </span>
                                <span className="flex items-center gap-1.5 font-mono text-[10px] uppercase text-zinc-400">
                                  <span className="text-[#eff3ff]">Personal</span>
                                  <span>·</span>
                                  <span>{ws.role}</span>
                                  <span>·</span>
                                  <span>{ws.plan_tier}</span>
                                  {selected && <Check className="h-3 w-3 text-emerald-400" />}
                                </span>
                              </button>
                            );
                          })}
                        </div>
                      )}

                      <div className="max-h-56 overflow-y-auto border-b border-zinc-800/80 p-2">
                        <div className="px-2 py-1 font-mono text-[10px] uppercase tracking-wider text-zinc-500">
                          Organization Workspaces ({orgWorkspaces.length})
                        </div>
                        {orgWorkspaces.length === 0 ? (
                          <div className="px-2 py-2 text-[11px] text-zinc-500">
                            No organization workspaces yet.
                          </div>
                        ) : (
                          orgWorkspaces.map((ws) => {
                            const selected = ws.id === activeWorkspace?.id;
                            return (
                              <button
                                key={ws.id}
                                type="button"
                                onClick={() => {
                                  setActiveWorkspaceId(ws.id);
                                  setMenuOpen(false);
                                }}
                                className={`flex w-full items-center justify-between rounded px-2 py-1.5 text-left text-xs ${
                                  selected ? "bg-zinc-800/80 text-white" : "text-zinc-300 hover:bg-zinc-900"
                                }`}
                              >
                                <span className="flex items-center gap-2 truncate">
                                  <Building2 className="h-3.5 w-3.5 shrink-0 text-cyan-400" />
                                  <span className="truncate">{ws.name}</span>
                                </span>
                                <span className="flex items-center gap-1.5 font-mono text-[10px] uppercase text-zinc-400">
                                  <span className="text-cyan-300">Org</span>
                                  <span>·</span>
                                  <span>{ws.role}</span>
                                  <span>·</span>
                                  <span>{ws.plan_tier}</span>
                                  {selected && <Check className="h-3 w-3 text-emerald-400" />}
                                </span>
                              </button>
                            );
                          })
                        )}
                      </div>

                      <div className="p-2">
                        <button
                          type="button"
                          onClick={() => {
                            setMenuOpen(false);
                            setCreateOpen(true);
                          }}
                          className="flex w-full items-center gap-2 rounded px-2 py-1.5 text-xs font-medium text-[#f1b28e] hover:bg-zinc-900"
                        >
                          <Plus className="h-3.5 w-3.5" /> Create Organization Workspace
                        </button>
                      </div>
                    </div>
                  </>
                )}
              </div>
            )}
          </div>

          <nav className="hidden md:flex items-center gap-7 text-[13px] font-medium text-[#a1a1aa]">
            <Link href="/" className="hover:text-[#eff3ff] transition-colors whitespace-nowrap">
              Home
            </Link>
            <Link
              href="/dashboard"
              prefetch={authenticated ? undefined : false}
              className={pathname === "/dashboard" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] transition-colors whitespace-nowrap"}
            >
              Analytics
            </Link>
            <Link
              href="/policies"
              prefetch={authenticated ? undefined : false}
              className={pathname === "/policies" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] transition-colors whitespace-nowrap"}
            >
              Policies
            </Link>
            <Link
              href="/account"
              prefetch={authenticated ? undefined : false}
              className={pathname === "/account" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] transition-colors whitespace-nowrap"}
            >
              Account
            </Link>
            {authenticated && (
              <Link
                href="/device"
                className={pathname === "/device" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] transition-colors whitespace-nowrap"}
              >
                Link CLI
              </Link>
            )}
          </nav>

          <div className="flex shrink-0 items-center gap-3 text-[13px]">
            <button
              type="button"
              onClick={() => setDownloadOpen(true)}
              className="inline-flex h-9 items-center gap-1.5 rounded-full border border-[#27272a] bg-[#18181b] px-3.5 text-[13px] font-medium text-[#eff3ff] hover:border-zinc-500 transition-colors whitespace-nowrap"
            >
              <Download className="h-3.5 w-3.5 text-[#c65d24]" /> Download
            </button>
            {loading ? (
              <span className="font-mono text-xs text-zinc-500">...</span>
            ) : authenticated ? (
              <>
                {user?.email && (
                  <span className="hidden xl:inline max-w-[180px] truncate font-mono text-xs text-[#a1a1aa]">
                    {user.email}
                  </span>
                )}
                <button
                  type="button"
                  onClick={logout}
                  className="inline-flex h-9 items-center gap-1.5 rounded-full border border-[#27272a] bg-[#2d2d2d] px-4 text-[13px] font-medium text-[#eff3ff] hover:bg-[#3a3a3d] transition-colors whitespace-nowrap"
                >
                  <LogOut className="h-3.5 w-3.5" /> Sign Out
                </button>
              </>
            ) : (
              <>
                <Link href="/login" className="text-[13px] font-medium text-[#a1a1aa] hover:text-[#eff3ff] transition-colors whitespace-nowrap">
                  Sign In
                </Link>
                <Link
                  href="/login"
                  className="inline-flex h-9 items-center rounded-full bg-[#c65d24] px-4 text-[13px] font-medium text-[#eff3ff] hover:bg-[#d96f34] transition-colors whitespace-nowrap"
                >
                  Get Started
                </Link>
              </>
            )}
          </div>
        </div>
        <nav className="flex md:hidden items-center gap-5 overflow-x-auto border-t border-[#27272a]/70 px-5 py-2.5 text-[13px] font-medium text-[#a1a1aa]">
          <Link href="/" className="hover:text-[#eff3ff] whitespace-nowrap">
            Home
          </Link>
          <Link
            href="/dashboard"
            prefetch={authenticated ? undefined : false}
            className={pathname === "/dashboard" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] whitespace-nowrap"}
          >
            Analytics
          </Link>
          <Link
            href="/policies"
            prefetch={authenticated ? undefined : false}
            className={pathname === "/policies" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] whitespace-nowrap"}
          >
            Policies
          </Link>
          <Link
            href="/account"
            prefetch={authenticated ? undefined : false}
            className={pathname === "/account" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] whitespace-nowrap"}
          >
            Account
          </Link>
          {authenticated && (
            <Link
              href="/device"
              className={pathname === "/device" ? "text-[#eff3ff] whitespace-nowrap" : "hover:text-[#eff3ff] whitespace-nowrap"}
            >
              Link CLI
            </Link>
          )}
        </nav>
      </header>

      {createOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-md rounded-lg border border-[#27272a] bg-[#111113] p-6 shadow-2xl">
            <div className="flex items-center justify-between border-b border-[#27272a] pb-3">
              <div>
                <h2 className="font-display-wg text-sm font-medium text-[#eff3ff]">Create Organization Workspace</h2>
                <p className="text-xs text-zinc-400">
                  Collaborate across shared repositories, team seats, and fleet policies.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setCreateOpen(false)}
                className="rounded p-1 text-zinc-400 hover:bg-zinc-800 hover:text-white"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            <form onSubmit={handleCreateOrg} className="mt-4 space-y-4 text-sm">
              <div>
                <label className="mb-1.5 block text-xs font-medium text-zinc-300">Organization Name</label>
                <input
                  required
                  value={orgName}
                  onChange={(e) => {
                    const val = e.target.value;
                    setOrgName(val);
                    if (!slugTouched) {
                      setOrgSlug(toSlug(val));
                    }
                  }}
                  placeholder="Acme Engineering"
                  className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 text-sm text-[#eff3ff] focus:border-[#c65d24] focus:outline-none"
                />
              </div>

              <div>
                <label className="mb-1.5 block text-xs font-medium text-zinc-300">Workspace Slug</label>
                <input
                  value={orgSlug}
                  onChange={(e) => {
                    setSlugTouched(true);
                    setOrgSlug(e.target.value);
                  }}
                  placeholder="acme-engineering"
                  className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 font-mono text-sm text-[#eff3ff] focus:border-[#c65d24] focus:outline-none"
                />
              </div>

              <div>
                <label className="mb-1.5 block text-xs font-medium text-zinc-300">
                  Enterprise SSO Domain (optional)
                </label>
                <input
                  value={ssoDomain}
                  onChange={(e) => setSsoDomain(e.target.value)}
                  placeholder="acme.com"
                  className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 font-mono text-sm text-[#eff3ff] focus:border-[#c65d24] focus:outline-none"
                />
              </div>

              {createErr && <p className="text-xs text-rose-400">{createErr}</p>}

              <div className="flex items-center justify-end gap-2.5 pt-2">
                <button
                  type="button"
                  onClick={() => setCreateOpen(false)}
                  className="h-9 rounded-lg border border-[#27272a] bg-[#18181b] px-4 text-xs font-medium text-zinc-300 hover:text-[#eff3ff]"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={creating}
                  className="h-9 rounded-full bg-[#c65d24] px-5 text-xs font-medium text-[#eff3ff] hover:bg-[#d96f34] disabled:opacity-50"
                >
                  {creating ? "Creating..." : "Create Workspace"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {downloadOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-2xl rounded-xl border border-[#27272a] bg-[#111113] p-6 shadow-2xl space-y-5">
            <div className="flex items-start justify-between gap-4">
              <div>
                <h2 className="font-display-wg text-lg font-medium text-[#eff3ff]">
                  Download Wineguard Desktop &amp; CLI
                </h2>
                <p className="mt-0.5 text-xs text-[#a1a1aa]">
                  {release
                    ? `Latest release v${release.version} · published ${new Date(release.published_at).toLocaleDateString()}`
                    : "Official desktop installers with verified SHA-256 checksums."}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setDownloadOpen(false)}
                className="text-zinc-400 hover:text-[#eff3ff]"
                aria-label="Close download modal"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {releaseLoading ? (
              <div className="space-y-2.5">
                <div className="h-16 animate-pulse rounded-lg border border-[#27272a] bg-[#18181b]" />
                <div className="h-16 animate-pulse rounded-lg border border-[#27272a] bg-[#18181b]" />
              </div>
            ) : releaseErr ? (
              <div className="rounded-lg border border-rose-500/30 bg-rose-500/10 p-3 font-mono text-xs text-rose-300">
                {releaseErr}
              </div>
            ) : release ? (
              <>
                {(release.notes || release.changelog) && (
                  <div className="rounded-lg border border-[#27272a] bg-[#18181b] px-4 py-3 text-xs leading-relaxed text-zinc-300">
                    {release.notes || release.changelog}
                  </div>
                )}

                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                  {[
                    { key: "darwin-arm64", label: "macOS (Apple Silicon)" },
                    { key: "darwin-amd64", label: "macOS (Intel)" },
                    { key: "windows-amd64", label: "Windows (x64)" },
                    { key: "linux-amd64", label: "Linux (x64)" },
                  ].map((plat) => {
                    const asset = release.platforms?.[plat.key];
                    if (!asset) return null;
                    return (
                      <div
                        key={plat.key}
                        className="flex flex-col justify-between rounded-xl border border-[#27272a] bg-[#18181b] p-4 space-y-3"
                      >
                        <div>
                          <div className="text-sm font-medium text-[#eff3ff]">{plat.label}</div>
                          <div className="mt-1 truncate font-mono text-[11px] text-zinc-400">
                            SHA-256: {asset.sha256 || "published in release SHA256SUMS.txt"}
                          </div>
                        </div>
                        <div className="flex items-center gap-2">
                          <a
                            href={asset.url}
                            target="_blank"
                            rel="noreferrer"
                            className="inline-flex h-8 flex-1 items-center justify-center gap-1.5 rounded-lg bg-[#c65d24] px-3 text-xs font-medium text-[#eff3ff] hover:bg-[#d96f34]"
                          >
                            <Download className="h-3.5 w-3.5" /> Download
                          </a>
                          {asset.sha256 && (
                            <button
                              type="button"
                              onClick={() => copySnippet(`sha-${plat.key}`, asset.sha256)}
                              className="inline-flex h-8 items-center gap-1 rounded-lg border border-[#27272a] bg-[#111113] px-2.5 font-mono text-[11px] text-zinc-300 hover:text-[#eff3ff]"
                            >
                              {copiedId === `sha-${plat.key}` ? (
                                <Check className="h-3 w-3 text-emerald-400" />
                              ) : (
                                <Copy className="h-3 w-3" />
                              )}
                              SHA
                            </button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </>
            ) : null}

            <div className="rounded-xl border border-[#27272a] bg-[#18181b] p-4 space-y-2.5">
              <div className="flex items-center gap-2 font-mono text-[11px] uppercase tracking-wider text-[#a1a1aa]">
                <Terminal className="h-3.5 w-3.5 text-[#c65d24]" /> CLI Quick Install
              </div>
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-[#27272a] bg-[#0b0b0c] px-3 py-2 font-mono text-xs text-zinc-200">
                <span className="truncate">brew install wineguard || curl -fsSL https://get.wineguard.dev | sh</span>
                <button
                  type="button"
                  onClick={() =>
                    copySnippet("cli-install", "curl -fsSL https://get.wineguard.dev | sh")
                  }
                  className="inline-flex items-center gap-1 text-[11px] text-[#f1b28e] hover:underline"
                >
                  {copiedId === "cli-install" ? (
                    <Check className="h-3 w-3 text-emerald-400" />
                  ) : (
                    <Copy className="h-3 w-3" />
                  )}
                  Copy curl
                </button>
              </div>
            </div>
          </div>
        </div>
      )}
    </>
  );
}
