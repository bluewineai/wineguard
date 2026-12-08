import type { Metadata } from "next";
import { headers } from "next/headers";
import { WorkspaceProvider } from "@/components/WorkspaceProvider";
import { PortalShell } from "@/components/PortalShell";
import "./globals.css";

export const metadata: Metadata = {
  title: "Wineguard — Time-Travel & Runtime Guardrail for AI Coding Agents",
  description:
    "Intercept destructive shell commands, env leaks, and MCP tool rug-pulls before they execute, and surgically undo or rewind any individual agent step.",
};

export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  // Reading headers forces per-request SSR so Next.js injects the request CSP nonce onto all bootstrap scripts.
  await headers();

  return (
    <html lang="en" className="dark">
      <body className="min-h-screen bg-[#2d2d2d] font-sans text-[#eff3ff] antialiased selection:bg-[#c65d24]/30 selection:text-[#eff3ff]">
        <WorkspaceProvider>
          <PortalShell>{children}</PortalShell>
        </WorkspaceProvider>
      </body>
    </html>
  );
}
