import { useEffect, useState } from "react";
import { listen } from "@tauri-apps/api/event";
import { getInplaceSession } from "../lib/tauri";
import type { InplaceSession } from "../types";
import { EditorWindow } from "./EditorWindow";

/**
 * Persistent, pre-warmed transparent window that hosts in-place annotations over the
 * frozen native capture overlay. Keeping one reusable window alive keeps macOS WebKit
 * XPC processes, React, and the Editor chunk hot for sub-frame handoff while freeing
 * canvas buffers between sessions via `inplace-reset`.
 */
export function InplaceEditorWindow() {
  const [session, setSession] = useState<InplaceSession | null>(null);

  useEffect(() => {
    let active = true;
    const unlisteners: (() => void)[] = [];

    void listen<InplaceSession>("inplace-session", (e) => {
      if (active) setSession(e.payload);
    }).then((fn) => {
      if (active) unlisteners.push(fn);
      else fn();
    });

    void listen<string | null>("inplace-reset", (e) => {
      if (!active) return;
      const targetId = e.payload;
      setSession((prev) => {
        if (!prev) return null;
        if (targetId && prev.capture_id !== targetId) return prev;
        return null;
      });
    }).then((fn) => {
      if (active) unlisteners.push(fn);
      else fn();
    });

    // Fetch once on mount in case a session was published before listeners attached.
    void getInplaceSession()
      .then((s) => {
        if (active && s) setSession((prev) => prev ?? s);
      })
      .catch(() => {});

    return () => {
      active = false;
      for (const fn of unlisteners) fn();
    };
  }, []);

  if (!session) return null;
  return (
    <EditorWindow
      key={session.capture_id}
      captureId={session.capture_id}
      inplace={session}
    />
  );
}
