import React from "react";
import ReactDOM from "react-dom/client";
import "./index.css";
import { isMacPlatform } from "./lib/hotkeys";

document.documentElement.dataset.platform = isMacPlatform()
  ? "macos"
  : "windows";

async function mountWindow() {
  const params = new URLSearchParams(window.location.search);
  const win = params.get("window") ?? "preferences";
  const id = params.get("id") ?? "";

  let element: React.ReactElement;
  switch (win) {
    case "editor": {
      const { EditorWindow } = await import("./windows/EditorWindow");
      element = <EditorWindow captureId={id} />;
      break;
    }
    case "inplace": {
      const { InplaceEditorWindow } = await import(
        "./windows/InplaceEditorWindow"
      );
      element = <InplaceEditorWindow />;
      break;
    }
    case "overlay": {
      const { OverlayWindow } = await import("./windows/OverlayWindow");
      element = <OverlayWindow />;
      break;
    }
    case "pin": {
      const { PinWindow } = await import("./windows/PinWindow");
      element = <PinWindow captureId={id} />;
      break;
    }
    case "thumbnail": {
      const { ThumbnailWindow } = await import("./windows/ThumbnailWindow");
      element = <ThumbnailWindow captureId={id} />;
      break;
    }
    case "scroll-hud": {
      const { ScrollHudWindow } = await import("./windows/ScrollHudWindow");
      element = <ScrollHudWindow />;
      break;
    }
    case "preferences":
    default: {
      const { PreferencesWindow } = await import("./windows/PreferencesWindow");
      element = <PreferencesWindow />;
      break;
    }
  }

  ReactDOM.createRoot(document.getElementById("root")!).render(
    <React.StrictMode>{element}</React.StrictMode>,
  );
}

void mountWindow();
