import type { Metadata } from "next";
import type { ReactNode } from "react";
import { RootProvider } from "fumadocs-ui/provider";
import "./globals.css";

export const metadata: Metadata = {
  title: {
    default: "Wineguard Docs",
    template: "%s | Wineguard Docs",
  },
  description:
    "CLI reference, CEL policy schema, shadow-Git recovery, and SQL rollback documentation for Wineguard.",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body className="flex min-h-screen flex-col">
        <RootProvider>{children}</RootProvider>
      </body>
    </html>
  );
}
