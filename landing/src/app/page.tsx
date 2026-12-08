"use client";

import { useState } from "react";
import Link from "next/link";
import { Check, Menu, X } from "lucide-react";
import { ContactSalesModal } from "@/components/ContactSalesModal";
import { useWorkspace } from "@/components/WorkspaceProvider";

type InstallMode = "brew" | "curl";

const DOCS_URL = process.env.NEXT_PUBLIC_DOCS_URL || "http://localhost:3001";
const GITHUB_URL = "https://github.com/sreetejadusi/wineguard";
const INSTAGRAM_URL = "https://www.instagram.com/bluewine.ai";

const INSTALL_BY_MODE: Record<InstallMode, string> = {
  brew: "brew install wineguard",
  curl: "curl -fsSL https://get.wineguard.dev | sh",
};

const OS_COMMANDS = {
  macos: { label: "macOS", cmd: "brew install wineguard" },
  windows: { label: "Windows", cmd: "winget install Bluewine.Wineguard" },
  linux: { label: "Linux", cmd: "curl -fsSL https://get.wineguard.dev | sh" },
} as const;

export default function LandingPage() {
  const { authenticated, loading: authLoading } = useWorkspace();
  const [installMode, setInstallMode] = useState<InstallMode>("brew");
  const [copiedCmd, setCopiedCmd] = useState(false);
  const [osNotice, setOsNotice] = useState<string>("");
  const [contactOpen, setContactOpen] = useState(false);
  const [docModal, setDocModal] = useState<string | null>(null);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  const getStartedHref = !authLoading && authenticated ? "/dashboard" : "/login";
  const activeCommand = INSTALL_BY_MODE[installMode];

  function copyInstallCommand() {
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      navigator.clipboard.writeText(activeCommand).catch(() => {});
    }
    setCopiedCmd(true);
    setTimeout(() => setCopiedCmd(false), 1600);
  }

  function handleOsDownload(os: keyof typeof OS_COMMANDS) {
    const entry = OS_COMMANDS[os];
    if (os === "macos") {
      setInstallMode("brew");
    } else if (os === "linux") {
      setInstallMode("curl");
    }
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      navigator.clipboard.writeText(entry.cmd).catch(() => {});
    }
    setOsNotice(`Copied ${entry.label} install command: ${entry.cmd}`);
    setTimeout(() => setOsNotice(""), 3200);
  }

  return (
    <div className="min-h-screen w-full overflow-x-clip bg-[#2d2d2d] text-[#eff3ff]">
      {/* Hero Backdrop Canvas + Warm Ambient Copper Glow + Robot Illustration */}
      <div className="relative overflow-hidden">
        <img
          src="/images/hero-glow.svg"
          alt=""
          aria-hidden
          className="pointer-events-none select-none absolute -left-[260px] -top-[220px] h-[980px] w-[1120px] max-w-none opacity-85"
        />

        {/* Header Navigation */}
        <header className="relative z-20 mx-auto max-w-[1440px] px-5 pt-6 sm:px-8 sm:pt-8 lg:px-10">
          <div className="flex items-center justify-between gap-4">
            <Link
              href="/"
              className="font-display-wg text-[22px] sm:text-[24px] font-medium leading-none tracking-[-0.04em] text-[#eff3ff] shrink-0"
            >
              Wineguard
            </Link>

            <nav
              aria-label="Primary"
              className="hidden md:flex items-center gap-8 lg:gap-10 font-sans-wg text-[15px] lg:text-[16px] font-medium text-[#eff3ff]/90"
            >
              <a href={DOCS_URL} className="hover:text-[#eff3ff] transition-colors whitespace-nowrap">
                Docs
              </a>
              <a href="#features" className="hover:text-[#eff3ff] transition-colors whitespace-nowrap">
                Features
              </a>
              <button
                type="button"
                onClick={() => setContactOpen(true)}
                className="cursor-pointer hover:text-[#eff3ff] transition-colors whitespace-nowrap"
              >
                For Enterprises
              </button>
            </nav>

            <div className="flex items-center gap-2.5 shrink-0">
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noopener noreferrer"
                aria-label="GitHub repository"
                className="inline-flex size-9 sm:size-auto sm:h-9 sm:px-4 items-center justify-center gap-1.5 rounded-full border border-[#eff3ff]/12 bg-[#2d2d2d]/90 font-sans-wg text-[12.5px] font-medium text-[#eff3ff] hover:bg-[#3a3a3d] transition-colors whitespace-nowrap"
              >
                <img
                  src="/images/icon-github.svg"
                  alt=""
                  width={15}
                  height={15}
                  className="size-[15px] shrink-0"
                />
                <span className="hidden sm:inline">Github</span>
              </a>

              <Link
                href={getStartedHref}
                className="inline-flex h-9 items-center justify-center rounded-full bg-[#c65d24] px-4 sm:px-5 font-sans-wg text-[12.5px] font-medium text-[#eff3ff] hover:bg-[#d96f34] transition-colors whitespace-nowrap"
              >
                Get Started
              </Link>

              <button
                type="button"
                onClick={() => setMobileMenuOpen((v) => !v)}
                aria-label="Toggle navigation menu"
                className="inline-flex md:hidden size-9 items-center justify-center rounded-full border border-[#eff3ff]/12 bg-[#2d2d2d] text-[#eff3ff] hover:bg-[#3a3a3d]"
              >
                {mobileMenuOpen ? <X className="size-4" /> : <Menu className="size-4" />}
              </button>
            </div>
          </div>

          {mobileMenuOpen && (
            <nav
              aria-label="Mobile"
              className="mt-4 flex flex-col gap-3 rounded-xl border border-[#3f3f46]/50 bg-[#111113]/95 p-4 md:hidden font-sans-wg text-[15px] font-medium text-[#eff3ff]/90 backdrop-blur-md"
            >
              <a href={DOCS_URL} onClick={() => setMobileMenuOpen(false)}>
                Docs
              </a>
              <a href="#features" onClick={() => setMobileMenuOpen(false)}>
                Features
              </a>
              <button
                type="button"
                onClick={() => {
                  setMobileMenuOpen(false);
                  setContactOpen(true);
                }}
                className="text-left cursor-pointer"
              >
                For Enterprises
              </button>
            </nav>
          )}
        </header>

        {/* Hero Section */}
        <section className="relative z-10 mx-auto max-w-[1440px] px-5 pt-14 sm:px-8 sm:pt-20 lg:px-10 lg:pt-28">
          <div className="relative flex flex-col lg:block">
            <div className="relative z-10 max-w-[880px] pb-8 sm:pb-12 lg:pb-32">
              <h1 className="font-display-wg text-[34px] font-normal leading-[1.06] tracking-[-0.04em] text-[#eff3ff] sm:text-[48px] lg:text-[56px] xl:text-[60px]">
                <span className="lg:whitespace-nowrap">Time-Travel &amp; Runtime Guardrail</span>
                <br />
                for AI Coding Agents
              </h1>

              <p className="mt-5 max-w-[680px] font-sans-wg text-base font-normal leading-[1.55] text-[#eff3ff]/90 sm:text-lg lg:text-[21px]">
                Intercept destructive shell commands, env leaks, and MCP tool rug-pulls before they
                execute, and surgically undo or rewind any individual agent step.
              </p>

              {/* Copyable Install Command Pill */}
              <div className="mt-8 w-full max-w-[448px] rounded-xl border border-[#27272a] bg-[#111113] p-1.5 pl-3 sm:pl-4 shadow-[inset_0px_1px_0px_0px_rgba(255,255,255,0.06)]">
                <div className="flex w-full items-center justify-between gap-1.5 sm:gap-2">
                  <div className="flex min-w-0 items-center gap-1.5 sm:gap-2.5">
                    <span className="font-mono-wg text-[12px] sm:text-[13px] font-normal text-[#a1a1aa] select-none">$</span>
                    <code className="truncate font-mono-wg text-[11.5px] sm:text-[13px] font-normal text-[#eff3ff]">
                      {activeCommand}
                    </code>
                  </div>

                  <div className="flex shrink-0 items-center gap-1">
                    <div className="inline-flex rounded-lg border border-[#27272a]/70 bg-[#18181b] p-0.5">
                      <button
                        type="button"
                        onClick={() => setInstallMode("brew")}
                        className={`cursor-pointer rounded-md px-1.5 sm:px-2 py-1 font-mono-wg text-[10.5px] sm:text-[11px] font-medium transition-colors ${
                          installMode === "brew"
                            ? "bg-[#2d2d2d] text-[#eff3ff]"
                            : "text-[#a1a1aa] hover:text-[#eff3ff]"
                        }`}
                      >
                        brew
                      </button>
                      <button
                        type="button"
                        onClick={() => setInstallMode("curl")}
                        className={`cursor-pointer rounded-md px-1.5 sm:px-2 py-1 font-mono-wg text-[10.5px] sm:text-[11px] font-medium transition-colors ${
                          installMode === "curl"
                            ? "bg-[#2d2d2d] text-[#eff3ff]"
                            : "text-[#a1a1aa] hover:text-[#eff3ff]"
                        }`}
                      >
                        curl
                      </button>
                    </div>

                    <button
                      type="button"
                      onClick={copyInstallCommand}
                      aria-label="Copy install command"
                      className="flex size-8 cursor-pointer items-center justify-center rounded-md border border-[#27272a] bg-[#18181b] hover:bg-[#2d2d2d] transition-colors"
                    >
                      {copiedCmd ? (
                        <Check className="size-4 text-emerald-400" />
                      ) : (
                        <img
                          src="/images/icon-copy.svg"
                          alt=""
                          width={16}
                          height={16}
                          className="size-4"
                        />
                      )}
                    </button>
                  </div>
                </div>
              </div>

              {/* Hero Primary CTA Row */}
              <div className="mt-5 flex flex-wrap items-center gap-4">
                <Link
                  href={getStartedHref}
                  className="inline-flex h-10 items-center justify-center gap-2 rounded-full bg-[#eff3ff] px-5 font-sans-wg text-sm font-medium text-[#09090b] hover:bg-white transition-colors"
                >
                  <span>Get Started</span>
                  <img
                    src="/images/icon-arrow-white.svg"
                    alt=""
                    width={16}
                    height={16}
                    className="size-4 shrink-0"
                  />
                </Link>

                <a
                  href={DOCS_URL}
                  className="inline-flex h-10 items-center justify-center rounded-full border border-[#27272a] bg-[#111113] px-5 font-sans-wg text-sm font-medium text-[#eff3ff] hover:border-[#3f3f46] hover:bg-[#18181b] transition-colors"
                >
                  Read the Docs
                </a>
              </div>
            </div>

            {/* Hero Right Artwork (sits flush at hero bottom edge above integrations strip) */}
            <div className="pointer-events-none select-none mx-auto -mb-14 mt-2 w-full max-w-[440px] lg:mx-0 lg:mb-0 lg:mt-0 lg:absolute lg:right-0 lg:-bottom-[78px] lg:w-[46%] lg:max-w-[660px]">
              <img
                src="/images/hero-agent-tree.png"
                alt="Autonomous coding agent protected under a canopy"
                className="w-full h-auto object-contain [mask-image:linear-gradient(to_right,transparent_0%,black_18%,black_100%)]"
              />
            </div>
          </div>
        </section>
      </div>

      {/* Full-Bleed White Integrations Bar */}
      <section aria-label="Supported AI Coding Environments">
        <p className="py-1.5 text-center font-sans-wg text-[11px] font-light uppercase tracking-[0.06em] text-[#eff3ff]/85">
          WORKS OUT OF THE BOX WITH
        </p>

        <div className="flex min-h-[54px] w-full items-center justify-center bg-[#eff3ff] py-3">
          <div className="mx-auto flex max-w-7xl flex-wrap items-center justify-center gap-x-10 gap-y-4 px-6 sm:gap-x-16 lg:gap-x-20">
            <div className="relative h-[22px] w-[70px] shrink-0 overflow-hidden">
              <img
                src="/images/logo-codex.png"
                alt="Codex"
                className="pointer-events-none mix-blend-multiply absolute left-[-13.53%] top-[-18.69%] h-[140.62%] w-[127.86%] max-w-none"
              />
            </div>

            <div className="relative h-[22px] w-[96px] shrink-0 overflow-hidden">
              <img
                src="/images/logo-claude.png"
                alt="Claude"
                className="pointer-events-none mix-blend-multiply absolute left-0 top-[-74.39%] h-[239.89%] w-full max-w-none"
              />
            </div>

            <div className="relative h-[22px] w-[92px] shrink-0">
              <img
                src="/images/logo-cursor.png"
                alt="Cursor"
                className="pointer-events-none mix-blend-multiply size-full object-contain"
              />
            </div>

            <div className="relative h-[22px] w-[134px] shrink-0">
              <img
                src="/images/logo-openhands.png"
                alt="OpenHands"
                className="pointer-events-none mix-blend-multiply size-full object-contain"
              />
            </div>

            <div className="flex shrink-0 items-center gap-2">
              <div className="flex size-6 shrink-0 items-center justify-center">
                <div className="size-[22px] flex-none rotate-[2.21deg]">
                  <img
                    src="/images/logo-mcp.png"
                    alt="Model Context Protocols"
                    className="pointer-events-none mix-blend-multiply size-full object-contain"
                  />
                </div>
              </div>
              <span className="font-sans-wg text-[15.5px] font-medium leading-none tracking-[-0.02em] text-[#2d2d2d] whitespace-nowrap">
                Model Context Protocols
              </span>
            </div>
          </div>
        </div>
      </section>

      {/* Get the Wineguard App Showcase */}
      <section id="features" className="mx-auto max-w-[1440px] px-5 pt-20 sm:px-8 lg:px-10 lg:pt-28">
        <h2 className="font-display-wg text-[32px] font-normal leading-[1.1] tracking-[-0.04em] text-[#eff3ff] sm:text-[44px] lg:text-[56px]">
          Get the Wineguard App
        </h2>

        <div className="mt-10 grid grid-cols-1 items-center gap-10 lg:mt-14 lg:grid-cols-12 lg:gap-12">
          {/* App Showcase Cards Stage proportionally scaled at all viewport widths */}
          <div className="lg:col-span-8">
            <div className="relative pt-[4%] pb-[28%] sm:pb-[26%] lg:pb-[22%] pr-0 sm:pr-6">
              <div className="relative aspect-[16/9] w-full rounded-[28px] bg-[#d9d9d9] sm:rounded-[44px]">
                {/* Top floating metric pill (142:11) */}
                <div className="absolute right-[8%] -top-[7%] h-[28%] w-[29%] rounded-[20px] bg-[#b4b4b4] sm:rounded-[36px]" />

                {/* Left stacked nav pills proportionally sized (6 pills, never overlaps next block) */}
                <div className="absolute left-[4.8%] top-[53%] bottom-[-42%] flex w-[29%] flex-col justify-between gap-[6%]">
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                  <div className="flex-1 rounded-full bg-[#b4b4b4]" />
                </div>

                {/* Bottom right floating card (142:10) */}
                <div className="absolute left-[54%] -right-1 sm:-right-7 -bottom-[15%] h-[29%] rounded-[20px] bg-[#b4b4b4] sm:rounded-[36px]" />
              </div>
            </div>
          </div>

          {/* OS Download Actions */}
          <div className="lg:col-span-4 flex justify-center lg:justify-end">
            <div className="flex w-full max-w-[270px] flex-col items-center">
              <button
                type="button"
                onClick={() => handleOsDownload("macos")}
                className="flex h-13 sm:h-[58px] w-full cursor-pointer items-center justify-center rounded-full bg-[#eff3ff] px-6 font-sans-wg text-[17px] sm:text-[19px] font-medium text-[#09090b] hover:bg-white transition-colors whitespace-nowrap"
              >
                Download for MacOS
              </button>

              <p className="mt-2.5 text-center font-sans-wg text-[14px] font-medium text-[#eff3ff]/90">
                works with Intel/Apple Silicon
              </p>

              <button
                type="button"
                onClick={() => handleOsDownload("windows")}
                className="mt-8 flex h-13 sm:h-[58px] w-full cursor-pointer items-center justify-center rounded-full bg-[#eff3ff] px-6 font-sans-wg text-[17px] sm:text-[19px] font-medium text-[#09090b] hover:bg-white transition-colors whitespace-nowrap"
              >
                Download for Windows
              </button>

              <button
                type="button"
                onClick={() => handleOsDownload("linux")}
                className="mt-3.5 flex h-13 sm:h-[58px] w-full cursor-pointer items-center justify-center rounded-full bg-[#eff3ff] px-6 font-sans-wg text-[17px] sm:text-[19px] font-medium text-[#09090b] hover:bg-white transition-colors whitespace-nowrap"
              >
                Download for Linux
              </button>

              {osNotice && (
                <p className="mt-3 text-center font-mono-wg text-xs leading-relaxed text-[#eff3ff]/80">
                  {osNotice}
                </p>
              )}
            </div>
          </div>
        </div>
      </section>

      {/* Architecture Statement */}
      <section className="mx-auto max-w-[1440px] px-5 pt-24 text-center sm:px-8 lg:px-10 lg:pt-32">
        <h2 className="font-display-wg text-[28px] font-medium leading-[1.15] tracking-[-0.04em] text-[#eff3ff] sm:text-[38px] lg:text-[46px]">
          Wraps around the agent,
          <br />
          Tracks projects individually, locally, cryptographically
        </h2>

        <p className="mx-auto mt-5 max-w-3xl font-display-wg text-base font-light leading-[1.45] tracking-[-0.03em] text-[#eff3ff]/85 sm:text-xl lg:text-[26px]">
          your code is never stored in our servers. only encrypted metrics are collected, but never shared
        </p>
      </section>

      {/* Graphics / Doodle Placeholder Strip matching Figma 143:104 */}
      <section className="my-16 flex h-[180px] w-full items-center justify-center bg-[#d9d9d9] px-5 sm:my-24 sm:h-[230px]">
        <p className="text-center font-display-wg text-xl font-medium tracking-[-0.04em] text-black sm:text-3xl lg:text-[38px]">
          PUT ANY GOOD DOODLE OR GRAPHICS HERE
        </p>
      </section>

      {/* Bottom Production CTA */}
      <section className="mx-auto max-w-[1440px] px-5 pt-4 text-center sm:px-8 lg:px-10">
        <h2 className="font-display-wg text-[34px] font-medium leading-[1.08] tracking-[-0.045em] text-[#eff3ff] sm:text-[54px] lg:text-[72px]">
          Let your agents
          <br />
          touch Production without fear.
        </h2>

        <div className="mt-9 flex flex-wrap items-center justify-center gap-4">
          <Link
            href={getStartedHref}
            className="inline-flex h-10 items-center justify-center gap-2 rounded-full bg-[#c65d24] px-5 font-sans-wg text-sm font-medium text-[#d9d9d9] hover:bg-[#d96f34] hover:text-[#eff3ff] transition-colors"
          >
            <span>Get Started</span>
            <img
              src="/images/icon-arrow-dark.svg"
              alt=""
              width={16}
              height={16}
              className="size-4 shrink-0"
            />
          </Link>

          <a
            href={DOCS_URL}
            className="inline-flex h-10 items-center justify-center rounded-full border border-[#d9d9d9]/80 bg-[#111113] px-5 font-sans-wg text-sm font-medium text-[#eff3ff] hover:border-white hover:bg-[#18181b] transition-colors"
          >
            Read the Docs
          </a>
        </div>
      </section>

      {/* Giant Gradient Brand Wordmark matching Figma 143:85 */}
      <div className="mt-16 flex justify-center overflow-hidden px-2 sm:mt-24">
        <div
          aria-hidden
          className="select-none bg-gradient-to-b from-[#202020] from-[18%] via-[#c65d24] via-[47%] to-[#eff3ff] bg-clip-text text-center font-display-wg text-[clamp(66px,18.2vw,278px)] font-medium leading-none tracking-[-0.06em] text-transparent whitespace-nowrap"
        >
          Wineguard
        </div>
      </div>

      {/* Footer matching Figma 143:86-96 */}
      <footer className="mx-auto mt-10 max-w-[1440px] px-5 pb-12 pt-6 sm:px-8 lg:px-10">
        <div className="grid grid-cols-2 gap-4 text-center sm:grid-cols-3 md:flex md:items-center md:justify-between font-sans-wg text-[16px] sm:text-[18px] font-light text-white/95">
          <button
            type="button"
            onClick={() => setDocModal("Terms & Conditions")}
            className="cursor-pointer hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Terms &amp; Conditions
          </button>

          <button
            type="button"
            onClick={() => setDocModal("Privacy Policy")}
            className="cursor-pointer hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Privacy Policy
          </button>

          <button
            type="button"
            onClick={() => setDocModal("Software Agreement")}
            className="cursor-pointer hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Software Agreement
          </button>

          <a
            href={INSTAGRAM_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Instagram
          </a>

          <a
            href={GITHUB_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Github
          </a>

          <button
            type="button"
            onClick={() => setContactOpen(true)}
            className="cursor-pointer hover:text-[#eff3ff] transition-colors whitespace-nowrap"
          >
            Contact
          </button>
        </div>

        <div className="mx-auto mt-12 flex w-[89px] flex-col items-center">
          <div className="flex items-center justify-center">
            <div className="relative size-[35px] overflow-hidden">
              <img
                src="/images/logo-bluewine.png"
                alt="Bluewine"
                className="pointer-events-none absolute left-0 top-0 h-[98.63%] w-[380.16%] max-w-none"
              />
            </div>
          </div>
          <div className="relative aspect-[89/35] w-full overflow-hidden">
            <img
              src="/images/logo-bluewine.png"
              alt=""
              className="pointer-events-none absolute left-[-49.44%] top-0 h-[98.63%] w-[149.5%] max-w-none"
            />
          </div>
        </div>
      </footer>

      <ContactSalesModal open={contactOpen} onClose={() => setContactOpen(false)} />

      {docModal && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="legal-doc-title"
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
        >
          <div className="w-full max-w-md rounded-xl border border-[#27272a] bg-[#111113] p-6 shadow-2xl">
            <div className="flex items-center justify-between border-b border-[#27272a] pb-3">
              <h3 id="legal-doc-title" className="font-display-wg text-base font-medium text-[#eff3ff]">
                {docModal}
              </h3>
              <button
                type="button"
                onClick={() => setDocModal(null)}
                aria-label="Close modal"
                className="cursor-pointer rounded-md p-1.5 text-[#a1a1aa] hover:bg-[#2d2d2d] hover:text-[#eff3ff]"
              >
                <X className="size-4" />
              </button>
            </div>
            <p className="mt-4 font-sans-wg text-sm leading-relaxed text-[#a1a1aa]">
              Bluewine Intelligence Private Limited operates Wineguard with zero source-code retention: agent steps,
              CEL guardrails, and Myers shadow-Git snapshots stay strictly local in your repository. Full{" "}
              {docModal.toLowerCase()} documentation is available in{" "}
              <a href={DOCS_URL} className="text-[#c65d24] hover:underline">
                docs
              </a>{" "}
              or via our enterprise support desk.
            </p>
            <div className="mt-5 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setDocModal(null)}
                className="cursor-pointer rounded-full border border-[#27272a] bg-[#18181b] px-4 py-2 text-xs font-medium text-[#eff3ff] hover:bg-[#2d2d2d]"
              >
                Close
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
