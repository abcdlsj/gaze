import { useState } from "react";
import { Check } from "lucide-react";

/** Compact macOS-style contextual help badge with hover/focus popover. */
export function TooltipBadge({ text }: { text: string }) {
  const [open, setOpen] = useState(false);
  return (
    <span
      className="relative inline-flex items-center"
      onMouseEnter={() => setOpen(true)}
      onMouseLeave={() => setOpen(false)}
    >
      <button
        type="button"
        aria-label={text}
        onFocus={() => setOpen(true)}
        onBlur={() => setOpen(false)}
        className="inline-flex h-[15px] w-[15px] cursor-default items-center justify-center rounded-full border border-black/[0.11] bg-[#F2F2F5] text-[10px] font-semibold leading-none text-[#52525B] transition hover:border-black/[0.2] hover:bg-[#E7E7EC] hover:text-[#141416] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#007AFF]/35"
      >
        ?
      </button>
      {open && (
        <span
          role="tooltip"
          className="animate-pop-in pointer-events-none absolute left-1/2 top-full z-50 mt-1.5 w-52 -translate-x-1/2 rounded-[8px] border border-black/[0.1] bg-white/[0.97] px-2.5 py-1.5 text-left text-[11.5px] font-normal leading-snug text-[#2C2C30] shadow-[0_8px_22px_rgba(0,0,0,0.13)] backdrop-blur-md"
        >
          {text}
        </span>
      )}
    </span>
  );
}

/** Authentic macOS radio control with recessed white ring when unchecked. */
export function MacRadio({
  checked,
  label,
  onClick,
}: {
  checked: boolean;
  label: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      role="radio"
      aria-checked={checked}
      onClick={onClick}
      className="group inline-flex cursor-pointer items-center gap-[7px] rounded-[5px] py-0.5 text-[12.5px] text-[#141416] transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#007AFF]/35 focus-visible:ring-offset-1"
    >
      <span
        className={`flex h-[15px] w-[15px] shrink-0 items-center justify-center rounded-full transition-all duration-150 group-active:scale-[0.93] ${
          checked
            ? "mac-blue-fill border border-transparent"
            : "border border-black/[0.22] bg-white shadow-[inset_0_0.5px_1.5px_rgba(0,0,0,0.06)] group-hover:border-black/[0.34] group-hover:bg-[#FAFAFC]"
        }`}
      >
        {checked && (
          <span className="h-[5.5px] w-[5.5px] rounded-full bg-white shadow-[0_0.5px_1px_rgba(0,0,0,0.18)]" />
        )}
      </span>
      <span className="leading-none">{label}</span>
    </button>
  );
}

/** Authentic macOS checkbox control with recessed white box when unchecked. */
export function MacCheckbox({
  checked,
  label,
  onClick,
}: {
  checked: boolean;
  label: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={checked}
      onClick={onClick}
      className="group inline-flex cursor-pointer items-center gap-[7px] rounded-[5px] py-0.5 text-[12.5px] text-[#141416] transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#007AFF]/35 focus-visible:ring-offset-1"
    >
      <span
        className={`flex h-[15px] w-[15px] shrink-0 items-center justify-center rounded-[4.5px] transition-all duration-150 group-active:scale-[0.93] ${
          checked
            ? "mac-blue-fill border border-transparent text-white"
            : "border border-black/[0.22] bg-white shadow-[inset_0_0.5px_1.5px_rgba(0,0,0,0.06)] group-hover:border-black/[0.34] group-hover:bg-[#FAFAFC]"
        }`}
      >
        {checked && <Check className="h-[10px] w-[10px] stroke-[3.2]" />}
      </span>
      <span className="leading-none">{label}</span>
    </button>
  );
}
