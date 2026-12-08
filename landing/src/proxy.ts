import { NextRequest, NextResponse } from "next/server";

const PROTECTED_PREFIXES = ["/dashboard", "/policies", "/account", "/device"];

function isProtectedPath(pathname: string): boolean {
  return PROTECTED_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`)
  );
}

function sanitizeNextTarget(pathname: string, search: string): string {
  const candidate = `${pathname}${search}`;
  if (/^\/(?![/\\])[^\r\n\\]*$/.test(candidate)) {
    return candidate;
  }
  return "/dashboard";
}

function resolveMiddlewareOrigin(): string {
  const raw = (process.env.NEXT_PUBLIC_MIDDLEWARE_URL || "http://localhost:8080").trim();
  try {
    return new URL(raw).origin;
  } catch {
    return raw.replace(/\/+$/, "");
  }
}

function generateNonce(): string {
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

function buildCspHeader(nonce: string): string {
  const isDev = process.env.NODE_ENV !== "production";
  const middlewareOrigin = resolveMiddlewareOrigin();
  return [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}'${isDev ? " 'unsafe-inline' 'unsafe-eval'" : ""}`,
    `style-src 'self'${isDev ? " 'unsafe-inline'" : ""}`,
    `connect-src 'self' ${middlewareOrigin}`,
    "img-src 'self' data:",
    "font-src 'self' data:",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join("; ");
}

export function proxy(request: NextRequest) {
  const nonce = generateNonce();
  const cspHeader = buildCspHeader(nonce);

  if (isProtectedPath(request.nextUrl.pathname)) {
    const accessToken = request.cookies.get("wg_access_token")?.value?.trim();
    const refreshToken = request.cookies.get("wg_refresh_token")?.value?.trim();

    if (!accessToken && !refreshToken) {
      const nextPath = sanitizeNextTarget(request.nextUrl.pathname, request.nextUrl.search);
      const forwardedHost = request.headers.get("x-forwarded-host") || request.headers.get("host");
      const forwardedProto =
        request.headers.get("x-forwarded-proto") ||
        request.nextUrl.protocol.replace(/:$/, "") ||
        "http";
      const baseOrigin = forwardedHost ? `${forwardedProto}://${forwardedHost}` : request.url;
      const loginUrl = new URL("/login", baseOrigin);
      loginUrl.searchParams.set("next", nextPath);
      const redirectResp = NextResponse.redirect(loginUrl);
      redirectResp.headers.set("Content-Security-Policy", cspHeader);
      return redirectResp;
    }
  }

  const requestHeaders = new Headers(request.headers);
  requestHeaders.set("x-nonce", nonce);
  requestHeaders.set("Content-Security-Policy", cspHeader);

  const response = NextResponse.next({
    request: {
      headers: requestHeaders,
    },
  });
  response.headers.set("Content-Security-Policy", cspHeader);
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon\\.ico|fonts/|images/).*)"],
};
