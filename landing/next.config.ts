import type { NextConfig } from "next";

const isDev = process.env.NODE_ENV !== "production";

function resolveMiddlewareOrigin(): string {
  const raw = (process.env.NEXT_PUBLIC_MIDDLEWARE_URL || "http://localhost:8080").trim();
  try {
    return new URL(raw).origin;
  } catch {
    return raw.replace(/\/+$/, "");
  }
}

const middlewareOrigin = resolveMiddlewareOrigin();

const staticCspDirectives = [
  "default-src 'self'",
  `script-src 'self'${isDev ? " 'unsafe-inline' 'unsafe-eval'" : ""}`,
  `style-src 'self'${isDev ? " 'unsafe-inline'" : ""}`,
  `connect-src 'self' ${middlewareOrigin}`,
  "img-src 'self' data:",
  "font-src 'self' data:",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join("; ");

const commonSecurityHeaders = [
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
  ...(process.env.NODE_ENV === "production"
    ? [{ key: "Strict-Transport-Security", value: "max-age=31536000; includeSubDomains" }]
    : []),
];

const nextConfig: NextConfig = {
  reactStrictMode: true,
  productionBrowserSourceMaps: false,
  async headers() {
    return [
      {
        source: "/:path*",
        headers: commonSecurityHeaders,
      },
      {
        source: "/_next/:path*",
        headers: [{ key: "Content-Security-Policy", value: staticCspDirectives }],
      },
      {
        source: "/fonts/:path*",
        headers: [{ key: "Content-Security-Policy", value: staticCspDirectives }],
      },
      {
        source: "/images/:path*",
        headers: [{ key: "Content-Security-Policy", value: staticCspDirectives }],
      },
    ];
  },
};

export default nextConfig;
