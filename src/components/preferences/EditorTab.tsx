import { Check } from "lucide-react";
import type { AppSettings } from "../../types";
import { MacCheckbox } from "./controls";

interface Props {
  settings: AppSettings;
  onChange: (patch: Partial<AppSettings>) => void;
}

const PRESET_COLORS = [
  "#EF4444",
  "#F97316",
  "#EAB308",
  "#22C55E",
  "#007AFF",
  "#8B5CF6",
  "#EC4899",
  "#18181B",
];

export function EditorTab({ settings, onChange }: Props) {
  const ed = settings.editor;
  const patchEditor = (patch: Partial<typeof ed>) =>
    onChange({ editor: { ...ed, ...patch } });

  return (
    <div className="flex flex-col px-5 py-3.5">
      <div className="grid grid-cols-[132px_1fr] items-center gap-x-3.5 gap-y-3">
        <div className="text-right text-[12.5px] text-[#3A3A40]">
          Color
        </div>
        <div className="flex items-center gap-2">
          <div className="flex items-center gap-1.5">
            {PRESET_COLORS.map((hex) => {
              const active = ed.default_color.toLowerCase() === hex.toLowerCase();
              return (
                <button
                  key={hex}
                  type="button"
                  aria-label={`Default color ${hex}`}
                  aria-pressed={active}
                  onClick={() => patchEditor({ default_color: hex })}
                  style={{ backgroundColor: hex }}
                  className={`flex h-[21px] w-[21px] cursor-pointer items-center justify-center rounded-full shadow-[inset_0_0_0_1px_rgba(0,0,0,0.16)] transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#007AFF]/45 focus-visible:ring-offset-2 ${
                    active
                      ? "ring-2 ring-[#007AFF] ring-offset-1.5"
                      : "hover:scale-110 active:scale-95"
                  }`}
                >
                  {active && (
                    <Check className="h-2.5 w-2.5 text-white stroke-[3.2]" />
                  )}
                </button>
              );
            })}
          </div>
          <span className="ml-auto rounded-[5px] border border-black/[0.08] bg-[#F6F6F8] px-1.5 py-0.5 font-mono text-[10.5px] uppercase text-[#52525B]">
            {ed.default_color}
          </span>
        </div>

        <div className="text-right text-[12.5px] text-[#3A3A40]">
          Stroke
        </div>
        <div className="flex items-center gap-2.5">
          <input
            type="range"
            aria-label="Default stroke width"
            min={1}
            max={12}
            value={ed.stroke_width}
            onChange={(e) =>
              patchEditor({ stroke_width: Number(e.target.value) })
            }
            className="gaze-slider flex-1"
            style={{
              background: `linear-gradient(to right, #007AFF 0%, #007AFF ${((ed.stroke_width - 1) / 11) * 100}%, #E5E5EA ${((ed.stroke_width - 1) / 11) * 100}%, #E5E5EA 100%)`,
            }}
          />
          <span className="w-11 text-right font-mono text-[11.5px] font-medium tabular-nums text-[#52525B]">
            {ed.stroke_width} px
          </span>
        </div>

        <div className="text-right text-[12.5px] text-[#3A3A40]">
          Text size
        </div>
        <div className="flex items-center gap-2.5">
          <input
            type="range"
            aria-label="Default text size"
            min={12}
            max={40}
            value={ed.font_size}
            onChange={(e) => patchEditor({ font_size: Number(e.target.value) })}
            className="gaze-slider flex-1"
            style={{
              background: `linear-gradient(to right, #007AFF 0%, #007AFF ${((ed.font_size - 12) / 28) * 100}%, #E5E5EA ${((ed.font_size - 12) / 28) * 100}%, #E5E5EA 100%)`,
            }}
          />
          <span className="w-11 text-right font-mono text-[11.5px] font-medium tabular-nums text-[#52525B]">
            {ed.font_size} pt
          </span>
        </div>

        <div className="text-right text-[12.5px] text-[#3A3A40]">
          Blur
        </div>
        <div className="flex items-center gap-2.5">
          <input
            type="range"
            aria-label="Default blur strength"
            min={4}
            max={28}
            value={ed.blur_strength}
            onChange={(e) =>
              patchEditor({ blur_strength: Number(e.target.value) })
            }
            className="gaze-slider flex-1"
            style={{
              background: `linear-gradient(to right, #007AFF 0%, #007AFF ${((ed.blur_strength - 4) / 24) * 100}%, #E5E5EA ${((ed.blur_strength - 4) / 24) * 100}%, #E5E5EA 100%)`,
            }}
          />
          <span className="w-11 text-right font-mono text-[11.5px] font-medium tabular-nums text-[#52525B]">
            {ed.blur_strength}
          </span>
        </div>
      </div>

      <div className="my-3.5 h-px bg-black/[0.08]" />

      <div className="grid grid-cols-[132px_1fr] items-start gap-x-3.5">
        <div className="pt-0.5 text-right text-[12.5px] text-[#3A3A40]">
          Auto-close
        </div>
        <div className="flex flex-col gap-2">
          <MacCheckbox
            checked={ed.copy_closes_editor}
            label="Close after copy"
            onClick={() =>
              patchEditor({ copy_closes_editor: !ed.copy_closes_editor })
            }
          />
          <MacCheckbox
            checked={ed.save_closes_editor}
            label="Close after save"
            onClick={() =>
              patchEditor({ save_closes_editor: !ed.save_closes_editor })
            }
          />
        </div>
      </div>
    </div>
  );
}
