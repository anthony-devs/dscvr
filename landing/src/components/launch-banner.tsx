"use client";

import { useEffect, useState } from "react";

// Product Hunt launch: live 6 Dec 2026, 00:00 Pacific (08:00 UTC), for 24 hours.
const LIVE_FROM = Date.UTC(2026, 11, 6, 8, 0, 0);
const LIVE_UNTIL = Date.UTC(2026, 11, 7, 8, 0, 0);
// After launch day, a quieter "launched" line until the end of the month.
const AFTER_UNTIL = Date.UTC(2027, 0, 1, 0, 0, 0);
const PH_URL = "https://www.producthunt.com/posts/dscvr-by-askpinda";
const KEY = "dscvr-ph-banner-closed";

/**
 * A slim bar above the page during the Product Hunt launch. The date is checked
 * in the browser, so it switches on and off by itself on a static build.
 */
export function LaunchBanner() {
  const [mode, setMode] = useState<"live" | "after" | null>(null);

  useEffect(() => {
    const now = Date.now();
    let closed = false;
    try {
      closed = sessionStorage.getItem(KEY) === "1";
    } catch {}
    if (closed) return;
    if (now >= LIVE_FROM && now < LIVE_UNTIL) setMode("live");
    else if (now >= LIVE_UNTIL && now < AFTER_UNTIL) setMode("after");
  }, []);

  if (!mode) return null;

  const close = () => {
    try {
      sessionStorage.setItem(KEY, "1");
    } catch {}
    setMode(null);
  };

  // Floating pill at the bottom: the site's nav is fixed to the top.
  return (
    <div className="fixed bottom-4 left-1/2 z-[60] w-[calc(100%-2rem)] max-w-xl -translate-x-1/2">
      <div className="flex items-center gap-2 rounded-full bg-neutral-900 py-2 pl-5 pr-2 text-sm text-white shadow-lg">
        <a href={PH_URL} target="_blank" rel="noopener" className="flex-1 font-medium hover:underline">
          {mode === "live"
            ? "DSCVR is live on Product Hunt today. Come tell us what you think →"
            : "DSCVR launched on Product Hunt. See what people said →"}
        </a>
        <button
          type="button"
          onClick={close}
          aria-label="Close"
          className="h-8 w-8 shrink-0 rounded-full text-white/70 hover:bg-white/10 hover:text-white"
        >
          ×
        </button>
      </div>
    </div>
  );
}
