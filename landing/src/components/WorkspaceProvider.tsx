"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { apiFetch, AuthMeResponse, MachineInfo, readApiError, UserProfile, WorkspaceInfo } from "@/lib/api";

const ACTIVE_WS_STORAGE_KEY = "wineguard_active_workspace_id";

interface CreateOrgInput {
  name: string;
  slug?: string;
  sso_domain?: string;
}

interface WorkspaceContextValue {
  workspaces: WorkspaceInfo[];
  activeWorkspace: WorkspaceInfo | null;
  activeWorkspaceId: string;
  setActiveWorkspaceId: (id: string) => void;
  user: UserProfile | null;
  machines: MachineInfo[];
  authenticated: boolean;
  loading: boolean;
  betaAllAccess: boolean;
  refreshWorkspaces: () => Promise<WorkspaceInfo[]>;
  createOrganizationWorkspace: (input: CreateOrgInput) => Promise<WorkspaceInfo>;
  updateWorkspace: (workspaceId: string, input: { name?: string; sso_domain?: string | null }) => Promise<WorkspaceInfo>;
  logout: () => Promise<void>;
}

const WorkspaceContext = createContext<WorkspaceContextValue | undefined>(undefined);

function pickDefaultWorkspace(list: WorkspaceInfo[], preferredId: string): WorkspaceInfo | null {
  if (list.length === 0) return null;
  if (preferredId) {
    const found = list.find((w) => w.id === preferredId);
    if (found) return found;
  }
  return list.find((w) => w.kind === "personal") || list[0];
}

export function WorkspaceProvider({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const [workspaces, setWorkspaces] = useState<WorkspaceInfo[]>([]);
  const [activeWorkspaceId, setActiveWorkspaceIdState] = useState<string>("");
  const [user, setUser] = useState<UserProfile | null>(null);
  const [machines, setMachines] = useState<MachineInfo[]>([]);
  const [authenticated, setAuthenticated] = useState(false);
  const [loading, setLoading] = useState(true);
  const [betaAllAccess, setBetaAllAccess] = useState(true);

  const setActiveWorkspaceId = useCallback((id: string) => {
    setActiveWorkspaceIdState(id);
    if (typeof window !== "undefined") {
      if (id) {
        localStorage.setItem(ACTIVE_WS_STORAGE_KEY, id);
      } else {
        localStorage.removeItem(ACTIVE_WS_STORAGE_KEY);
      }
    }
  }, []);

  const refreshWorkspaces = useCallback(async (): Promise<WorkspaceInfo[]> => {
    setLoading(true);
    try {
      const [meRes, wsRes] = await Promise.all([
        apiFetch("/v1/auth/me"),
        apiFetch("/v1/workspaces"),
      ]);

      if (!wsRes.ok && !meRes.ok) {
        setAuthenticated(false);
        setWorkspaces([]);
        setUser(null);
        setMachines([]);
        return [];
      }

      let list: WorkspaceInfo[] = [];
      let betaFlag: boolean | undefined;

      if (wsRes.ok) {
        const wsData = (await wsRes.json()) as {
          workspaces?: WorkspaceInfo[];
          beta_all_access?: boolean;
        };
        if (Array.isArray(wsData.workspaces)) {
          list = wsData.workspaces;
        }
        if (typeof wsData.beta_all_access === "boolean") {
          betaFlag = wsData.beta_all_access;
        }
      }

      if (meRes.ok) {
        const meData = (await meRes.json()) as AuthMeResponse;
        setUser(meData.user ?? null);
        setMachines(Array.isArray(meData.machines) ? meData.machines : []);
        if (list.length === 0 && Array.isArray(meData.workspaces)) {
          list = meData.workspaces;
        }
        if (betaFlag === undefined && typeof meData.beta_all_access === "boolean") {
          betaFlag = meData.beta_all_access;
        }
      }

      setWorkspaces(list);
      setAuthenticated(true);
      if (typeof betaFlag === "boolean") {
        setBetaAllAccess(betaFlag);
      }

      const storedId =
        typeof window !== "undefined" ? localStorage.getItem(ACTIVE_WS_STORAGE_KEY) || "" : "";
      const chosen = pickDefaultWorkspace(list, storedId || activeWorkspaceId);
      if (chosen) {
        setActiveWorkspaceId(chosen.id);
      } else {
        setActiveWorkspaceId("");
      }

      return list;
    } catch {
      setAuthenticated(false);
      setWorkspaces([]);
      setUser(null);
      setMachines([]);
      return [];
    } finally {
      setLoading(false);
    }
  }, [activeWorkspaceId, setActiveWorkspaceId]);

  useEffect(() => {
    refreshWorkspaces();
    // Load initial session/workspaces once on mount; explicit flows call refreshWorkspaces().
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const createOrganizationWorkspace = useCallback(
    async (input: CreateOrgInput): Promise<WorkspaceInfo> => {
      const res = await apiFetch("/v1/workspaces", {
        method: "POST",
        body: JSON.stringify({
          name: input.name.trim(),
          slug: input.slug?.trim() || undefined,
          kind: "organization",
          sso_domain: input.sso_domain?.trim() || undefined,
        }),
      });
      if (!res.ok) {
        throw new Error(await readApiError(res));
      }
      const data = (await res.json()) as { workspace: WorkspaceInfo };
      const created = data.workspace;
      setWorkspaces((prev) => {
        const next = prev.some((w) => w.id === created.id) ? prev : [...prev, created];
        return next;
      });
      setActiveWorkspaceId(created.id);
      return created;
    },
    [setActiveWorkspaceId]
  );

  const updateWorkspace = useCallback(
    async (
      workspaceId: string,
      input: { name?: string; sso_domain?: string | null }
    ): Promise<WorkspaceInfo> => {
      const res = await apiFetch(`/v1/workspaces/${encodeURIComponent(workspaceId)}`, {
        method: "PATCH",
        body: JSON.stringify(input),
      });
      if (!res.ok) {
        throw new Error(await readApiError(res));
      }
      const data = (await res.json()) as { workspace: WorkspaceInfo };
      const updated = data.workspace;
      setWorkspaces((prev) =>
        prev.map((w) => (w.id === updated.id ? { ...w, ...updated } : w))
      );
      return updated;
    },
    []
  );

  const logout = useCallback(async () => {
    try {
      await apiFetch("/v1/auth/logout", { method: "POST", body: "{}" });
    } catch {
      // Clear local state regardless of network failures.
    }
    setAuthenticated(false);
    setWorkspaces([]);
    setUser(null);
    setMachines([]);
    setActiveWorkspaceId("");
    router.push("/login");
  }, [router, setActiveWorkspaceId]);

  const activeWorkspace = useMemo(() => {
    if (workspaces.length === 0) return null;
    return workspaces.find((w) => w.id === activeWorkspaceId) || pickDefaultWorkspace(workspaces, "");
  }, [workspaces, activeWorkspaceId]);

  const value = useMemo<WorkspaceContextValue>(
    () => ({
      workspaces,
      activeWorkspace,
      activeWorkspaceId: activeWorkspace?.id || activeWorkspaceId,
      setActiveWorkspaceId,
      user,
      machines,
      authenticated,
      loading,
      betaAllAccess,
      refreshWorkspaces,
      createOrganizationWorkspace,
      updateWorkspace,
      logout,
    }),
    [
      workspaces,
      activeWorkspace,
      activeWorkspaceId,
      setActiveWorkspaceId,
      user,
      machines,
      authenticated,
      loading,
      betaAllAccess,
      refreshWorkspaces,
      createOrganizationWorkspace,
      updateWorkspace,
      logout,
    ]
  );

  return <WorkspaceContext.Provider value={value}>{children}</WorkspaceContext.Provider>;
}

export function useWorkspace() {
  const ctx = useContext(WorkspaceContext);
  if (!ctx) {
    throw new Error("useWorkspace must be used inside WorkspaceProvider");
  }
  return ctx;
}
