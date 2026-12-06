import { useEffect, useState } from "react";
import {
  CheckCircle2,
  FolderOpen,
  RefreshCw,
  RotateCcw,
  ShieldAlert,
} from "lucide-react";
import {
  checkPermissions,
  openPermissionSettings,
  openScreenshotsFolder,
  requestScreenPermission,
} from "../../lib/tauri";
import type { PermissionStatus } from "../../types";

interface Props {
  onResetDefaults: () => Promise<void>;
}

export function AdvancedTab({ onResetDefaults }: Props) {
  const [perms, setPerms] = useState<PermissionStatus | null>(null);
  const [resetDone, setResetDone] = useState(false);

  const loadPerms = async () => {
    try {
      const p = await checkPermissions();
      setPerms(p);
    } catch {
      // ignore
    }
  };

  useEffect(() => {
    void loadPerms();
  }, []);

  const handleReset = async () => {
    await onResetDefaults();
    setResetDone(true);
    setTimeout(() => setResetDone(false), 2000);
  };

  return (
    <div className="flex flex-col gap-3 px-5 py-3.5">
      {perms?.platform === "macos" && (
        <div className="rounded-lg border border-black/[0.09] bg-[#FAFAFC] p-3">
          <div className="mb-2 flex items-center justify-between">
            <div>
              <h3 className="text-[13px] font-semibold tracking-[-0.01em] text-[#141416]">
                Permissions
              </h3>
              <p className="text-[11.5px] text-[#52525B]">
                Required for capture and scrolling.
              </p>
            </div>
            <button
              type="button"
              onClick={() => void loadPerms()}
              className="mac-btn inline-flex h-[26px] cursor-pointer items-center gap-1.5 rounded-[6px] px-2.5 text-[11.5px] font-medium text-[#141416] transition"
            >
              <RefreshCw className="h-3 w-3 text-[#52525B]" />
              <span>Refresh</span>
            </button>
          </div>

          <div className="space-y-1.5">
            <div className="flex items-center justify-between rounded-[7px] border border-black/[0.08] bg-white px-3 py-2 shadow-[0_0.5px_1px_rgba(0,0,0,0.03)]">
              <div className="flex items-center gap-2.5">
                {perms.screen_recording ? (
                  <CheckCircle2 className="h-4 w-4 shrink-0 text-[#28A745]" />
                ) : (
                  <ShieldAlert className="h-4 w-4 shrink-0 text-[#D97706]" />
                )}
                <div>
                  <div className="text-[12.5px] font-medium leading-tight text-[#141416]">
                    Screen Recording
                  </div>
                  <div className="text-[11.5px] text-[#52525B]">
                    {perms.screen_recording ? "Ready to capture" : "Required for capture"}
                  </div>
                </div>
              </div>
              {perms.screen_recording ? (
                <span className="rounded-full bg-[#28A745]/[0.1] px-2 py-0.5 text-[11px] font-medium text-[#1E7E34]">
                  Granted
                </span>
              ) : (
                <button
                  type="button"
                  onClick={() => {
                    void requestScreenPermission();
                    void openPermissionSettings("screen_recording");
                  }}
                  className="mac-blue-fill h-[26px] cursor-pointer rounded-[6px] px-2.5 text-[11.5px] font-medium text-white antialiased transition hover:brightness-105 focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-[#007AFF]/25"
                >
                  Grant
                </button>
              )}
            </div>

            <div className="flex items-center justify-between rounded-[7px] border border-black/[0.08] bg-white px-3 py-2 shadow-[0_0.5px_1px_rgba(0,0,0,0.03)]">
              <div className="flex items-center gap-2.5">
                {perms.accessibility ? (
                  <CheckCircle2 className="h-4 w-4 shrink-0 text-[#28A745]" />
                ) : (
                  <ShieldAlert className="h-4 w-4 shrink-0 text-[#D97706]" />
                )}
                <div>
                  <div className="text-[12.5px] font-medium leading-tight text-[#141416]">
                    Accessibility
                  </div>
                  <div className="text-[11.5px] text-[#52525B]">
                    {perms.accessibility ? "Ready for scrolling" : "Required for scrolling"}
                  </div>
                </div>
              </div>
              {perms.accessibility ? (
                <span className="rounded-full bg-[#28A745]/[0.1] px-2 py-0.5 text-[11px] font-medium text-[#1E7E34]">
                  Granted
                </span>
              ) : (
                <button
                  type="button"
                  onClick={() => void openPermissionSettings("accessibility")}
                  className="mac-blue-fill h-[26px] cursor-pointer rounded-[6px] px-2.5 text-[11.5px] font-medium text-white antialiased transition hover:brightness-105 focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-[#007AFF]/25"
                >
                  Open Settings
                </button>
              )}
            </div>
          </div>
        </div>
      )}

      <div className="rounded-lg border border-black/[0.09] bg-[#FAFAFC] p-3">
        <h3 className="text-[13px] font-semibold tracking-[-0.01em] text-[#141416]">
          Storage
        </h3>
        <div className="mt-2 flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => void openScreenshotsFolder()}
            className="mac-btn inline-flex h-[28px] cursor-pointer items-center gap-1.5 rounded-[6px] px-2.5 text-[12px] font-medium text-[#141416] transition"
          >
            <FolderOpen className="h-3.5 w-3.5 text-[#52525B]" />
            <span>Open Folder</span>
          </button>

          <button
            type="button"
            onClick={() => void handleReset()}
            className="inline-flex h-[28px] cursor-pointer items-center gap-1.5 rounded-[6px] border border-black/[0.13] bg-white px-2.5 text-[12px] font-medium text-[#2C2C30] shadow-[0_0.5px_1.5px_rgba(0,0,0,0.05)] transition hover:border-[#D70015]/40 hover:bg-[#FF3B30]/[0.05] hover:text-[#D70015] active:bg-[#FF3B30]/[0.1] focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-[#FF3B30]/20"
          >
            <RotateCcw className="h-3.5 w-3.5" />
            <span>{resetDone ? "Defaults Restored" : "Reset Defaults"}</span>
          </button>
        </div>
      </div>
    </div>
  );
}
