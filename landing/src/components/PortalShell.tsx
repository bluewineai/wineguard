"use client";

import { usePathname } from "next/navigation";
import { PortalHeader } from "@/components/PortalHeader";

export function PortalShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const isLanding = pathname === "/";

  if (isLanding) {
    return <>{children}</>;
  }

  return (
    <>
      <PortalHeader />
      <main className="mx-auto max-w-7xl px-5 py-8 sm:px-8">{children}</main>
    </>
  );
}
