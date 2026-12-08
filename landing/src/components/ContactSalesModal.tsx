"use client";

import { useEffect, useState } from "react";
import { X } from "lucide-react";
import { apiFetch, readApiError } from "@/lib/api";

export function ContactSalesModal({
  open,
  onClose,
  defaultFullName = "",
  defaultWorkEmail = "",
}: {
  open: boolean;
  onClose: () => void;
  defaultFullName?: string;
  defaultWorkEmail?: string;
}) {
  const [fullName, setFullName] = useState(defaultFullName);
  const [workEmail, setWorkEmail] = useState(defaultWorkEmail);
  const [companyName, setCompanyName] = useState("");
  const [teamSize, setTeamSize] = useState("50-200");
  const [notes, setNotes] = useState("");
  const [status, setStatus] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [submitted, setSubmitted] = useState(false);

  useEffect(() => {
    if (defaultFullName && !fullName) setFullName(defaultFullName);
    if (defaultWorkEmail && !workEmail) setWorkEmail(defaultWorkEmail);
  }, [defaultFullName, defaultWorkEmail, fullName, workEmail]);

  if (!open) return null;

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSubmitting(true);
    setStatus("Submitting enterprise inquiry...");
    try {
      const res = await apiFetch("/v1/enterprise/inquiries", {
        method: "POST",
        body: JSON.stringify({
          full_name: fullName.trim(),
          work_email: workEmail.trim(),
          company_name: companyName.trim(),
          team_size: teamSize,
          notes: notes.trim(),
        }),
      });
      if (!res.ok) throw new Error(await readApiError(res));
      setSubmitted(true);
      setStatus("Received. Our engineering team will reach out shortly.");
    } catch (err) {
      setStatus(err instanceof Error ? err.message : "Failed to submit inquiry");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="contact-sales-title"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
    >
      <div className="w-full max-w-md rounded-xl border border-[#27272a] bg-[#111113] p-6 shadow-2xl">
        <div className="flex items-start justify-between border-b border-[#27272a] pb-4">
          <div>
            <h2 id="contact-sales-title" className="font-display-wg text-base font-medium text-[#eff3ff]">
              Enterprise — Contact Sales
            </h2>
            <p className="mt-1 text-xs leading-relaxed text-[#a1a1aa]">
              Unlimited seats, 10-year retention, SSO/SAML, compliance audit exports.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close enterprise dialog"
            className="cursor-pointer rounded-md p-1.5 text-[#a1a1aa] hover:bg-[#2d2d2d] hover:text-[#eff3ff]"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        {submitted ? (
          <div className="space-y-4 py-6 text-center">
            <p className="text-sm text-emerald-400">{status}</p>
            <button
              type="button"
              onClick={() => {
                setSubmitted(false);
                setStatus("");
                onClose();
              }}
              className="h-9 rounded-full border border-[#27272a] bg-[#18181b] px-5 text-xs font-medium text-[#eff3ff] hover:bg-[#2d2d2d]"
            >
              Close
            </button>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="mt-5 space-y-3 text-sm">
            <input
              required
              value={fullName}
              onChange={(e) => setFullName(e.target.value)}
              placeholder="Full name"
              className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 text-sm text-[#eff3ff] placeholder:text-zinc-500 focus:border-[#c65d24] focus:outline-none"
            />
            <input
              required
              type="email"
              value={workEmail}
              onChange={(e) => setWorkEmail(e.target.value)}
              placeholder="Work email"
              className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 text-sm text-[#eff3ff] placeholder:text-zinc-500 focus:border-[#c65d24] focus:outline-none"
            />
            <input
              required
              value={companyName}
              onChange={(e) => setCompanyName(e.target.value)}
              placeholder="Company / Organization"
              className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 text-sm text-[#eff3ff] placeholder:text-zinc-500 focus:border-[#c65d24] focus:outline-none"
            />
            <select
              value={teamSize}
              onChange={(e) => setTeamSize(e.target.value)}
              className="h-10 w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3 text-sm text-[#eff3ff] focus:border-[#c65d24] focus:outline-none"
            >
              <option value="10-50">10–50 engineers</option>
              <option value="50-200">50–200 engineers</option>
              <option value="200-1000">200–1,000 engineers</option>
              <option value="1000+">1,000+ engineers</option>
            </select>
            <textarea
              rows={3}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              placeholder="Compliance, SSO/SAML, or deployment notes (optional)"
              className="w-full rounded-lg border border-[#27272a] bg-[#18181b] px-3.5 py-2.5 text-sm text-[#eff3ff] placeholder:text-zinc-500 focus:border-[#c65d24] focus:outline-none"
            />
            {status && <p className="text-xs text-rose-400">{status}</p>}
            <button
              type="submit"
              disabled={submitting}
              className="h-10 w-full rounded-full bg-[#c65d24] text-sm font-medium text-[#eff3ff] hover:bg-[#d96f34] transition disabled:opacity-50"
            >
              {submitting ? "Submitting..." : "Request Enterprise Access"}
            </button>
          </form>
        )}
      </div>
    </div>
  );
}
