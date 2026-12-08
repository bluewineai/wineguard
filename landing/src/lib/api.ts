export const MIDDLEWARE_URL = (
  process.env.NEXT_PUBLIC_MIDDLEWARE_URL || "http://localhost:8080"
).replace(/\/+$/, "");

export interface UserProfile {
  id: string;
  email: string;
  full_name?: string;
  avatar_url?: string;
  auth_provider?: string;
}

export interface WorkspaceInfo {
  id: string;
  name: string;
  slug: string;
  kind: "personal" | "organization";
  owner_user_id: string;
  plan_tier: string;
  seat_limit: number;
  role: string;
  retention_days?: number;
  effective_retention_days?: number;
  retention_days_override?: number | null;
  sso_domain?: string | null;
  created_at?: string;
}

export interface MachineInfo {
  id: string;
  user_id?: string;
  machine_fingerprint?: string;
  hostname: string;
  os_arch: string;
  cli_version: string;
  active_mode?: string;
  wrapped_mcp_count?: number;
  daemon_online?: boolean;
  is_online: boolean;
  last_seen_at?: string;
  revoked_at: string | null;
  created_at?: string;
}

export interface WorkspaceInviteInfo {
  id: string;
  workspace_id: string;
  invited_email: string;
  role: string;
  invited_by?: string;
  expires_at: string;
  created_at?: string;
}

export interface AuthMeResponse {
  user: UserProfile | null;
  personal_workspace: WorkspaceInfo | null;
  organization_workspaces: WorkspaceInfo[];
  workspaces: WorkspaceInfo[];
  machines?: MachineInfo[];
  beta_all_access?: boolean;
}

export interface SeriesPoint {
  date: string;
  bucket?: string;
  allowed: number;
  warned: number;
  blocked: number;
  undos?: number;
  rewinds?: number;
  total_steps?: number;
}

export interface RepoStats {
  total_steps?: number;
  allowed?: number;
  warned?: number;
  blocked?: number;
  undos?: number;
  rewinds?: number;
  confirm_wait_sum_ms?: number;
  confirm_count?: number;
  bisect_count?: number;
  sql_rows_total?: number;
}

export interface TrackedRepository {
  id: string;
  workspace_id: string;
  repo_hash: string;
  repo_label: string;
  default_branch?: string;
  active_mode?: string;
  stats?: RepoStats;
  last_activity_at?: string;
}

export interface AgentSession {
  id: string;
  session_key?: string;
  repo_id?: string;
  repo_identifier: string;
  repo_name?: string;
  branch_name: string;
  agent_name: string;
  runtime_mode?: string;
  total_steps: number;
  allowed_steps?: number;
  warned_steps?: number;
  blocked_steps: number;
  undo_steps?: number;
  rewind_steps?: number;
  rewound_steps: number;
  started_at?: string;
  last_event_at?: string;
}

export interface StepEventItem {
  id: number;
  event_id: string;
  workspace_id: string;
  repo_id: string;
  repo_hash?: string;
  repo_label?: string;
  machine_id: string;
  session_key: string;
  step_number: number;
  branch: string;
  agent_name: string;
  tool_name: string;
  verdict: string;
  risk_category?: string;
  rule_label?: string;
  file_ext?: string;
  runtime_mode: string;
  latency_ms: number;
  db_dialect?: string;
  sql_rows_affected?: number;
  mcp_server?: string;
  confirm_wait_ms?: number;
  bisect_found?: boolean;
  created_at: string;
}

export interface MCPServerStats {
  calls: number;
  blocks: number;
}

export interface DBDialectStats {
  queries: number;
  rollbacks: number;
  rows_affected: number;
}

export interface BranchStats {
  steps: number;
  blocked: number;
  rewinds: number;
}

export interface AnalyticsAnomaly {
  bucket: string;
  date: string;
  total_steps: number;
  incidents: number;
  rate_pct: number;
  baseline_rate_pct: number;
  multiplier: number;
  reason: string;
}

export interface AuditLogItem {
  id: number;
  workspace_id: string;
  actor_user_id: string;
  actor_email?: string;
  actor_name?: string;
  action: string;
  metadata?: Record<string, unknown>;
  created_at: string;
}

export interface ReleasePlatformAsset {
  url: string;
  sha256: string;
}

export interface ReleaseManifest {
  version: string;
  published_at: string;
  notes?: string;
  changelog?: string;
  platforms: Record<string, ReleasePlatformAsset>;
}

export interface PlanDetails {
  tier: string;
  display_name?: string;
  retention_days?: number;
  max_machines_per_user: number;
  max_members?: number;
  sso_allowed?: boolean;
  fleet_policy_sync?: boolean;
  compliance_exports?: boolean;
}

const STATE_CHANGING_METHODS = new Set(["POST", "PUT", "PATCH", "DELETE"]);
const PROTECTED_PREFIXES = ["/dashboard", "/policies", "/account", "/device"];

let inFlightRefresh: Promise<boolean> | null = null;

export function getCsrfTokenFromCookie(): string {
  if (typeof document === "undefined") return "";
  const parts = document.cookie.split(";");
  for (const part of parts) {
    const idx = part.indexOf("=");
    if (idx === -1) continue;
    const key = part.slice(0, idx).trim();
    if (key === "wg_csrf_token") {
      try {
        return decodeURIComponent(part.slice(idx + 1).trim());
      } catch {
        return part.slice(idx + 1).trim();
      }
    }
  }
  return "";
}

function isProtectedPortalPath(pathname: string): boolean {
  return PROTECTED_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`)
  );
}

function redirectToLoginFromCurrentPath(): void {
  if (typeof window === "undefined") return;
  const pathname = window.location.pathname || "/";
  if (!isProtectedPortalPath(pathname)) return;
  const candidate = `${pathname}${window.location.search || ""}`;
  const safeNext = /^\/(?![/\\])[^\r\n\\]*$/.test(candidate) ? candidate : "/dashboard";
  window.location.assign(`/login?next=${encodeURIComponent(safeNext)}`);
}

async function tryRefreshCookieSession(): Promise<boolean> {
  if (!inFlightRefresh) {
    inFlightRefresh = (async () => {
      try {
        const headers = new Headers({ "Content-Type": "application/json" });
        const csrf = getCsrfTokenFromCookie();
        if (csrf) {
          headers.set("X-CSRF-Token", csrf);
        }
        const res = await fetch(`${MIDDLEWARE_URL}/v1/auth/refresh`, {
          method: "POST",
          credentials: "include",
          headers,
          body: "{}",
        });
        return res.ok;
      } catch {
        return false;
      } finally {
        inFlightRefresh = null;
      }
    })();
  }
  return inFlightRefresh;
}

/**
 * Wraps browser fetch calls to Wineguard Middleware with `credentials: "include"`,
 * attaches double-submit `X-CSRF-Token` from `wg_csrf_token` cookie on mutations,
 * and implements a single-flight 401 refresh interceptor before redirecting to `/login`.
 */
export async function apiFetch(path: string, init: RequestInit = {}): Promise<Response> {
  const url =
    path.startsWith("http://") || path.startsWith("https://")
      ? path
      : `${MIDDLEWARE_URL}${path.startsWith("/") ? "" : "/"}${path}`;

  const method = (init.method || "GET").toUpperCase();

  const buildHeaders = (): Headers => {
    const headers = new Headers(init.headers);
    if (typeof init.body === "string" && !headers.has("Content-Type")) {
      headers.set("Content-Type", "application/json");
    }
    if (STATE_CHANGING_METHODS.has(method) && !headers.has("X-CSRF-Token")) {
      const csrf = getCsrfTokenFromCookie();
      if (csrf) {
        headers.set("X-CSRF-Token", csrf);
      }
    }
    return headers;
  };

  const doFetch = () =>
    fetch(url, {
      ...init,
      method,
      headers: buildHeaders(),
      credentials: "include",
    });

  const res = await doFetch();
  const skipRefresh =
    path.includes("/v1/auth/refresh") ||
    path.includes("/v1/auth/login") ||
    path.includes("/v1/auth/signup") ||
    path.includes("/v1/auth/logout");

  if (res.status === 401 && !skipRefresh) {
    const refreshed = await tryRefreshCookieSession();
    if (refreshed) {
      return doFetch();
    }
    redirectToLoginFromCurrentPath();
  }
  return res;
}

export interface ApiErrorDetails {
  message: string;
  code?: string;
  details?: string[];
}

export async function readApiErrorDetails(res: Response): Promise<ApiErrorDetails> {
  const raw = (await res.text()).trim();
  if (!raw) {
    return { message: `Request failed (${res.status})` };
  }
  try {
    const parsed = JSON.parse(raw) as {
      error?: string;
      message?: string;
      code?: string;
      details?: string[];
    };
    return {
      message: parsed.error || parsed.message || raw,
      code: parsed.code,
      details: Array.isArray(parsed.details) ? parsed.details : undefined,
    };
  } catch {
    return { message: raw };
  }
}

export async function readApiError(res: Response): Promise<string> {
  const info = await readApiErrorDetails(res);
  return info.code ? `${info.message} (${info.code})` : info.message;
}
