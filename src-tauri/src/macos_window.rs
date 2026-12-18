use objc2::ffi::{
    objc_getAssociatedObject, objc_setAssociatedObject, OBJC_ASSOCIATION_RETAIN_NONATOMIC,
};
use objc2::rc::Retained;
use objc2::runtime::{AnyClass, AnyObject, Bool, MessageReceiver, NSObject};
use objc2::{define_class, msg_send, sel, DefinedClass, MainThreadMarker, MainThreadOnly};
use objc2_app_kit::{
    NSApplication, NSColor, NSEvent, NSScreen, NSView, NSWindow, NSWindowAnimationBehavior,
    NSWindowButton, NSWindowCollectionBehavior, NSWindowStyleMask,
};
use objc2_foundation::{NSNotification, NSNotificationCenter, NSPoint, NSRect, NSSize, NSString};
use std::cell::Cell;
use std::ffi::c_void;
use std::sync::atomic::{AtomicU64, Ordering};
use tauri::{WebviewWindow, Window};

static TRAFFIC_LIGHT_KEEPER_KEY: u8 = 0;
static FOCUS_FOLLOW_UP_GENERATION: AtomicU64 = AtomicU64::new(0);

struct TrafficLightKeeperIvars {
    window: *const NSWindow, // non-owning; associated object releases with window
    header_height: f64,
    left_inset: f64,
    applying: Cell<bool>,
}

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[ivars = TrafficLightKeeperIvars]
    #[name = "GazeTrafficLightKeeper"]
    struct GazeTrafficLightKeeper;

    impl GazeTrafficLightKeeper {
        #[unsafe(method(realign:))]
        fn realign(&self, _note: Option<&NSNotification>) {
            self.realign_now();
        }
    }
);

impl Drop for GazeTrafficLightKeeper {
    fn drop(&mut self) {
        let nc = NSNotificationCenter::defaultCenter();
        unsafe {
            nc.removeObserver(self);
        }
    }
}

impl GazeTrafficLightKeeper {
    fn new(
        mtm: MainThreadMarker,
        window: &NSWindow,
        header_height: f64,
        left_inset: f64,
    ) -> Retained<Self> {
        let this = mtm.alloc::<Self>().set_ivars(TrafficLightKeeperIvars {
            window: window as *const NSWindow,
            header_height,
            left_inset,
            applying: Cell::new(false),
        });
        let keeper: Retained<Self> = unsafe { msg_send![super(this), init] };

        let nc = NSNotificationCenter::defaultCenter();
        let names = [
            "NSWindowDidResizeNotification",
            "NSWindowDidEndLiveResizeNotification",
            "NSWindowDidBecomeKeyNotification",
            "NSWindowDidResignKeyNotification",
            "NSWindowDidExitFullScreenNotification",
            "NSWindowDidDeminiaturizeNotification",
        ];
        let win_obj: &AnyObject = window;
        for name in names {
            let ns_name = NSString::from_str(name);
            unsafe {
                nc.addObserver_selector_name_object(
                    &keeper,
                    sel!(realign:),
                    Some(&ns_name),
                    Some(win_obj),
                );
            }
        }
        if let Some(container) = window
            .standardWindowButton(NSWindowButton::CloseButton)
            .and_then(|b| unsafe { b.superview() })
            .and_then(|tb| unsafe { tb.superview() })
        {
            container.setPostsFrameChangedNotifications(true);
            let container_obj: &AnyObject = &container;
            let frame_note = NSString::from_str("NSViewFrameDidChangeNotification");
            unsafe {
                nc.addObserver_selector_name_object(
                    &keeper,
                    sel!(realign:),
                    Some(&frame_note),
                    Some(container_obj),
                );
            }
        }
        keeper.realign_now();
        keeper
    }

    fn realign_now(&self) {
        let ivars = self.ivars();
        if ivars.applying.get() || ivars.window.is_null() {
            return;
        }
        ivars.applying.set(true);
        let win: &NSWindow = unsafe { &*ivars.window };
        align_traffic_lights_on_window(win, ivars.header_height, ivars.left_inset);
        ivars.applying.set(false);
    }
}

fn align_traffic_lights_on_window(window: &NSWindow, header_height: f64, left_inset: f64) -> bool {
    let mask = window.styleMask();
    if !mask.contains(NSWindowStyleMask::Titled) || mask.contains(NSWindowStyleMask::FullScreen) {
        return false;
    }
    let (Some(close_btn), Some(mini_btn), Some(zoom_btn)) = (
        window.standardWindowButton(NSWindowButton::CloseButton),
        window.standardWindowButton(NSWindowButton::MiniaturizeButton),
        window.standardWindowButton(NSWindowButton::ZoomButton),
    ) else {
        return false;
    };
    let Some(titlebar_view) = (unsafe { close_btn.superview() }) else {
        return false;
    };
    let Some(container) = (unsafe { titlebar_view.superview() }) else {
        return false;
    };
    let Some(theme_frame) = (unsafe { container.superview() }) else {
        return false;
    };

    let mut c_frame = container.frame();
    let tf_bounds = theme_frame.bounds();
    let close_frame = close_btn.frame();
    if c_frame.size.height <= 0.0 || close_frame.size.height <= 0.0 {
        return false;
    }

    let target_origin_y = tf_bounds.size.height - header_height;
    if (c_frame.origin.y - target_origin_y).abs() > 0.5
        || (c_frame.size.height - header_height).abs() > 0.5
    {
        c_frame.origin.y = target_origin_y;
        c_frame.size.height = header_height;
        container.setFrame(c_frame);
    }

    let tb_bounds = titlebar_view.bounds();
    let top_inset = ((header_height - close_frame.size.height) / 2.0).round();
    let target_y = (tb_bounds.size.height - top_inset - close_frame.size.height).round();
    let raw_pitch = mini_btn.frame().origin.x - close_frame.origin.x;
    let pitch = if raw_pitch > 0.0 { raw_pitch } else { 20.0 };

    for (i, btn) in [close_btn, mini_btn, zoom_btn].into_iter().enumerate() {
        let mut bf = btn.frame();
        let target_x = left_inset + pitch * (i as f64);
        if (bf.origin.x - target_x).abs() > 0.5 || (bf.origin.y - target_y).abs() > 0.5 {
            bf.origin.x = target_x;
            bf.origin.y = target_y;
            btn.setFrame(bf);
        }
    }
    true
}

fn install_traffic_light_keeper_on_window(
    mtm: MainThreadMarker,
    window: &NSWindow,
    header_height: f64,
    left_inset: f64,
) -> bool {
    if !window.styleMask().contains(NSWindowStyleMask::Titled)
        || window
            .standardWindowButton(NSWindowButton::CloseButton)
            .is_none()
    {
        return false;
    }
    let win_ptr = (window as *const NSWindow) as *mut AnyObject;
    let key_ptr = &raw const TRAFFIC_LIGHT_KEEPER_KEY as *const c_void;
    let existing = unsafe { objc_getAssociatedObject(win_ptr, key_ptr) };
    if !existing.is_null() {
        let keeper: &GazeTrafficLightKeeper =
            unsafe { &*(existing as *const GazeTrafficLightKeeper) };
        keeper.realign_now();
        return true;
    }
    let keeper = GazeTrafficLightKeeper::new(mtm, window, header_height, left_inset);
    unsafe {
        objc_setAssociatedObject(
            win_ptr,
            key_ptr,
            Retained::as_ptr(&keeper) as *mut AnyObject,
            OBJC_ASSOCIATION_RETAIN_NONATOMIC,
        );
    }
    true
}

/// Installs the traffic-light alignment keeper on a titled macOS window (Editor or Preferences)
/// without attaching an `NSToolbar` (keeping macOS 26 window corners compact).
pub fn install_traffic_light_keeper(window: &WebviewWindow, header_height: f64, left_inset: f64) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };
        let Ok(raw_window) = win_handle.ns_window() else {
            return;
        };
        if raw_window.is_null() {
            return;
        }
        let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
        install_traffic_light_keeper_on_window(mtm, ns_window, header_height, left_inset);
    });
}

/// Unlocks native 120Hz ProMotion rendering on every `WKWebView` inside `window`
/// (disabling WebKit's default 60fps cap) and suppresses browser back/forward
/// swipe navigation gestures.
pub fn configure_webview_120hz(window: &WebviewWindow) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Ok(raw_window) = win_handle.ns_window() else {
            return;
        };
        if raw_window.is_null() {
            return;
        }
        // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
        let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
        let Some(content_view) = ns_window.contentView() else {
            return;
        };
        configure_webviews_in_view(&content_view);
    });
}

/// Canonical macOS Space/Fullscreen collection behavior so floating Gaze windows
/// (`pin-*`, `thumbnail`, `scroll-hud`, capture overlay) stay above regular desktops and native
/// fullscreen Spaces without triggering Space switches.
/// Deliberately omits `Stationary` because combining `Stationary` with `CanJoinAllSpaces` on an
/// ordered-out window can cause SkyLight to pin its `CGWindowID` to a stale Space across
/// sleep/wake or Mission Control Space churn.
pub(crate) fn floating_collection_behavior() -> NSWindowCollectionBehavior {
    NSWindowCollectionBehavior::CanJoinAllSpaces
        | NSWindowCollectionBehavior::FullScreenAuxiliary
        | NSWindowCollectionBehavior::IgnoresCycle
}

fn point_in_rect_inclusive(pt: NSPoint, rect: NSRect) -> bool {
    pt.x >= rect.origin.x
        && pt.x <= rect.origin.x + rect.size.width
        && pt.y >= rect.origin.y
        && pt.y <= rect.origin.y + rect.size.height
}

fn rect_intersection(a: NSRect, b: NSRect) -> Option<NSRect> {
    let min_x = a.origin.x.max(b.origin.x);
    let min_y = a.origin.y.max(b.origin.y);
    let max_x = (a.origin.x + a.size.width).min(b.origin.x + b.size.width);
    let max_y = (a.origin.y + a.size.height).min(b.origin.y + b.size.height);
    if max_x > min_x && max_y > min_y {
        Some(NSRect::new(
            NSPoint::new(min_x, min_y),
            NSSize::new(max_x - min_x, max_y - min_y),
        ))
    } else {
        None
    }
}

/// Checks whether a window frame has sufficient visible overlap with any connected display's
/// `visibleFrame` (plus a reachable top titlebar when `require_titlebar` is true). If stranded
/// off-screen (e.g. disconnected external monitor or stale coordinates after long uptime),
/// returns a centered/clamped replacement frame on the cursor's screen (or `screens[0]`).
pub(crate) fn heal_window_frame_for_screens(
    frame: NSRect,
    screens: &[(NSRect, NSRect)],
    cursor: NSPoint,
    require_titlebar: bool,
) -> Option<NSRect> {
    if screens.is_empty() {
        return None;
    }
    let min_vis = if require_titlebar { 64.0 } else { 48.0 };
    let min_vis_w = frame.size.width.max(1.0).min(min_vis);
    let min_vis_h = frame.size.height.max(1.0).min(min_vis);
    let top_y = frame.origin.y + frame.size.height;
    let is_reachable = screens.iter().any(|&(_, vis)| {
        if require_titlebar {
            let vis_min_y = vis.origin.y;
            let vis_max_y = vis.origin.y + vis.size.height;
            if top_y < vis_min_y + 32.0 || top_y > vis_max_y + 24.0 {
                return false;
            }
        }
        rect_intersection(frame, vis)
            .is_some_and(|inter| inter.size.width >= min_vis_w && inter.size.height >= min_vis_h)
    });
    if is_reachable {
        return None;
    }

    let (_, vis) = screens
        .iter()
        .find(|&&(screen_frame, _)| point_in_rect_inclusive(cursor, screen_frame))
        .copied()
        .unwrap_or(screens[0]);

    let w = frame.size.width.min(vis.size.width).max(1.0);
    let h = frame.size.height.min(vis.size.height).max(1.0);
    let x = (vis.origin.x + (vis.size.width - w) * 0.5).round();
    let y = (vis.origin.y + (vis.size.height - h) * 0.5).round();
    Some(NSRect::new(NSPoint::new(x, y), NSSize::new(w, h)))
}

fn ensure_window_on_visible_screen(
    mtm: MainThreadMarker,
    window: &NSWindow,
    require_titlebar: bool,
) -> bool {
    let screens: Vec<(NSRect, NSRect)> = NSScreen::screens(mtm)
        .iter()
        .map(|s| (s.frame(), s.visibleFrame()))
        .collect();
    if let Some(healed) = heal_window_frame_for_screens(
        window.frame(),
        &screens,
        NSEvent::mouseLocation(),
        require_titlebar,
    ) {
        window.setFrame_display(healed, true);
        window.invalidateShadow();
        true
    } else {
        false
    }
}

/// Forces SkyLight to detach a stale Space binding by cycling through `MoveToActiveSpace`
/// (mutually exclusive with `CanJoinAllSpaces`) and restoring the window's original
/// `collectionBehavior`.
pub(crate) fn rebind_window_to_active_space(window: &NSWindow, make_key: bool) {
    let orig = window.collectionBehavior();
    let rebind = (orig
        - NSWindowCollectionBehavior::CanJoinAllSpaces
        - NSWindowCollectionBehavior::Stationary)
        | NSWindowCollectionBehavior::MoveToActiveSpace;
    window.setCollectionBehavior(rebind);
    window.orderOut(None);
    if make_key {
        window.makeKeyAndOrderFront(None);
    } else {
        window.orderFrontRegardless();
    }
    window.setCollectionBehavior(orig);
    window.invalidateShadow();
}

/// Returns `true` when the macOS application is currently hidden (e.g. via `Cmd+H`).
pub fn is_app_hidden() -> bool {
    MainThreadMarker::new().is_some_and(|mtm| NSApplication::sharedApplication(mtm).isHidden())
}

/// Applies native floating, transparent, shadow, and optional circular corner-clipping settings
/// to a frameless `NSWindow` (idempotently guarding unchanged properties).
pub(crate) fn configure_floating_rounded_ns_window(window: &NSWindow, corner_radius: Option<f64>) {
    if window.animationBehavior() != NSWindowAnimationBehavior::None {
        window.setAnimationBehavior(NSWindowAnimationBehavior::None);
    }
    let behavior = floating_collection_behavior();
    if window.collectionBehavior() != behavior {
        window.setCollectionBehavior(behavior);
    }
    if window.isOpaque() {
        window.setOpaque(false);
    }
    window.setBackgroundColor(Some(&NSColor::clearColor()));
    if !window.hasShadow() {
        window.setHasShadow(true);
    }

    if let Some(radius) = corner_radius.filter(|&r| r > 0.0) {
        if let Some(content_view) = window.contentView() {
            content_view.setWantsLayer(true);
            // SAFETY: Valid AppKit/CoreAnimation selectors on layer-backed NSView.
            unsafe {
                let layer: *mut AnyObject = msg_send![&*content_view, layer];
                if !layer.is_null() {
                    let _: () = msg_send![layer, setCornerRadius: radius];
                    let _: () = msg_send![layer, setMasksToBounds: Bool::YES];
                    let has_curve: bool =
                        msg_send![layer, respondsToSelector: sel!(setCornerCurve:)];
                    if has_curve {
                        let circular = NSString::from_str("circular");
                        let _: () = msg_send![layer, setCornerCurve: &*circular];
                    }
                }
            }
        }
    }

    window.invalidateShadow();
}

/// Configures a floating/HUD WebviewWindow (`pin-*`, `thumbnail`, `scroll-hud`) on the macOS main
/// thread so it floats over fullscreen Spaces with native shadow and optional rounded corner clip.
pub fn configure_floating_rounded_window(window: &WebviewWindow, corner_radius: Option<f64>) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Ok(raw_window) = win_handle.ns_window() else {
            return;
        };
        if raw_window.is_null() {
            return;
        }
        // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
        let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
        configure_floating_rounded_ns_window(ns_window, corner_radius);
    });
}

/// Recomputes the native macOS window shadow after programmatic or interactive resizes on
/// transparent/frameless windows (such as `pin-*`).
pub fn invalidate_window_shadow(window: &Window) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Ok(raw_window) = win_handle.ns_window() else {
            return;
        };
        if raw_window.is_null() {
            return;
        }
        // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
        let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
        ns_window.invalidateShadow();
    });
}

/// Orders a floating window (`thumbnail`, `scroll-hud`) to the front across Spaces without
/// stealing keyboard focus from the active application, self-healing off-screen or stale-Space
/// bindings after long uptime.
pub fn show_window_without_focus(window: &WebviewWindow) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        if let Some(mtm) = MainThreadMarker::new() {
            let app = NSApplication::sharedApplication(mtm);
            if app.isHidden() {
                app.unhideWithoutActivation();
            }
            if let Ok(raw_window) = win_handle.ns_window() {
                if !raw_window.is_null() {
                    // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
                    let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
                    let behavior = floating_collection_behavior();
                    if ns_window.collectionBehavior() != behavior {
                        ns_window.setCollectionBehavior(behavior);
                    }
                    ensure_window_on_visible_screen(mtm, ns_window, false);
                    ns_window.orderFrontRegardless();
                    if !ns_window.isOnActiveSpace() || !ns_window.isVisible() {
                        rebind_window_to_active_space(ns_window, false);
                    }
                    ns_window.invalidateShadow();
                    return;
                }
            }
        }
        let _ = win_handle.show();
    });
}

fn is_app_active_and_window_key(mtm: MainThreadMarker, window: &NSWindow) -> bool {
    let app = NSApplication::sharedApplication(mtm);
    app.isActive() && window.isKeyWindow()
}

fn should_run_focus_follow_up(
    expected_generation: u64,
    current_generation: u64,
    is_visible: bool,
    is_active_and_key: bool,
) -> bool {
    expected_generation == current_generation && is_visible && !is_active_and_key
}

/// Activates Gaze on macOS, preferring macOS 14+ Cooperative Activation `[NSApp activate]`
/// so activation yields granted by launchers (Beck / Raycast / Spotlight) or Dock reopen are
/// honored cleanly, with fallback to `activateIgnoringOtherApps:` on macOS < 14.
fn activate_application(mtm: MainThreadMarker) {
    let app = NSApplication::sharedApplication(mtm);
    // SAFETY: Valid AppKit main-thread activation selectors.
    unsafe {
        let responds_activate: bool = msg_send![&*app, respondsToSelector: sel!(activate)];
        if responds_activate {
            let _: () = msg_send![&*app, activate];
        } else {
            let _: () = msg_send![&*app, activateIgnoringOtherApps: true];
        }
    }
}

/// Brings a Gaze window to the foreground on macOS without altering the app's
/// `ActivationPolicy::Accessory` state, self-healing hidden-app, miniaturized, off-screen, or
/// stale-Space states after long uptime.
pub fn activate_and_focus_window(window: &WebviewWindow, follow_up_ms: Option<u64>) {
    let generation = FOCUS_FOLLOW_UP_GENERATION.fetch_add(1, Ordering::AcqRel) + 1;
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };
        let app = NSApplication::sharedApplication(mtm);
        if app.isHidden() {
            app.unhideWithoutActivation();
        }
        if let Ok(raw_window) = win_handle.ns_window() {
            if !raw_window.is_null() {
                // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
                let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
                if ns_window.isMiniaturized() {
                    ns_window.deminiaturize(None);
                    let _ = win_handle.unminimize();
                }
                let require_titlebar = ns_window.styleMask().contains(NSWindowStyleMask::Titled);
                ensure_window_on_visible_screen(mtm, ns_window, require_titlebar);
                activate_application(mtm);
                ns_window.makeKeyAndOrderFront(None);
                if !ns_window.isOnActiveSpace() || !ns_window.isVisible() {
                    rebind_window_to_active_space(ns_window, true);
                    activate_application(mtm);
                }
                return;
            }
        }
        let _ = win_handle.unminimize();
        let _ = win_handle.show();
        let _ = win_handle.set_focus();
    });

    if let Some(delay_ms) = follow_up_ms.filter(|&ms| ms > 0) {
        let win_follow = window.clone();
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(delay_ms));
            if FOCUS_FOLLOW_UP_GENERATION.load(Ordering::Acquire) != generation {
                return;
            }
            let win_main = win_follow.clone();
            let _ = win_follow.run_on_main_thread(move || {
                let Some(mtm) = MainThreadMarker::new() else {
                    return;
                };
                let Ok(raw_window) = win_main.ns_window() else {
                    return;
                };
                if raw_window.is_null() {
                    return;
                }
                // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
                let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
                let current_generation = FOCUS_FOLLOW_UP_GENERATION.load(Ordering::Acquire);
                let on_active_space = ns_window.isOnActiveSpace();
                let active_and_key = is_app_active_and_window_key(mtm, ns_window) && on_active_space;
                if !should_run_focus_follow_up(
                    generation,
                    current_generation,
                    ns_window.isVisible(),
                    active_and_key,
                ) {
                    return;
                }
                activate_application(mtm);
                ns_window.makeKeyAndOrderFront(None);
                if !ns_window.isOnActiveSpace() {
                    rebind_window_to_active_space(ns_window, true);
                    activate_application(mtm);
                }
            });
        });
    }
}

fn find_webview_in_view(root: &NSView) -> Option<Retained<NSView>> {
    for subview in root.subviews().iter() {
        let cls_name = subview.class().name().to_string_lossy();
        if cls_name.contains("WebView") {
            return Some(subview);
        }
        if let Some(found) = find_webview_in_view(&subview) {
            return Some(found);
        }
    }
    None
}

/// Ensures the `WKWebView` inside `window` is the key window's first responder so
/// the very first mouse drag / keystroke after an overlay handoff is never swallowed.
pub(crate) fn focus_webview_first_responder(window: &NSWindow) {
    if let Some(content_view) = window.contentView() {
        if let Some(webview) = find_webview_in_view(&content_view) {
            window.makeFirstResponder(Some(&webview));
        }
    }
}

fn configure_webviews_in_view(root: &NSView) {
    for subview in root.subviews().iter() {
        let cls_name = subview.class().name().to_string_lossy();
        if cls_name.contains("WebView") {
            let view_obj: &AnyObject = &subview;
            let _ = unlock_webview_120hz(view_obj);
            disable_webview_nav_gestures(view_obj);
        }
        configure_webviews_in_view(&subview);
    }
}

fn disable_webview_nav_gestures(web_view: &AnyObject) {
    let setters = [
        sel!(setAllowsBackForwardNavigationGestures:),
        sel!(setAllowsMagnification:),
    ];
    for setter in setters {
        unsafe {
            let responds: bool = msg_send![web_view, respondsToSelector: setter];
            if responds {
                let (): () = web_view.send_message(setter, (Bool::NO,));
            }
        }
    }
}

fn unlock_webview_120hz(web_view: &AnyObject) -> bool {
    unsafe {
        let has_config: bool = msg_send![web_view, respondsToSelector: sel!(configuration)];
        if !has_config {
            return false;
        }
        let config: *mut AnyObject = msg_send![web_view, configuration];
        if config.is_null() {
            return false;
        }
        let has_prefs: bool = msg_send![config, respondsToSelector: sel!(preferences)];
        if !has_prefs {
            return false;
        }
        let prefs: *mut AnyObject = msg_send![config, preferences];
        if prefs.is_null() {
            return false;
        }
        disable_60fps_cap_on_preferences(&*prefs)
    }
}

/// Disables WebKit's `PreferPageRenderingUpdatesNear60FPSEnabled` cap via runtime
/// selector checks across both `_features` and `_experimentalFeatures`, degrading
/// cleanly to a no-op if the SPI is absent on future macOS versions.
pub(crate) fn disable_60fps_cap_on_preferences(prefs: &AnyObject) -> bool {
    let Some(prefs_cls) = AnyClass::get(c"WKPreferences") else {
        return false;
    };
    let Some(array_cls) = AnyClass::get(c"NSArray") else {
        return false;
    };
    let Some(string_cls) = AnyClass::get(c"NSString") else {
        return false;
    };

    let target_key = "PreferPageRenderingUpdatesNear60FPSEnabled";
    let variants = [
        (sel!(_features), sel!(_setEnabled:forFeature:)),
        (
            sel!(_experimentalFeatures),
            sel!(_setEnabled:forExperimentalFeature:),
        ),
    ];

    for (list_sel, set_sel) in variants {
        unsafe {
            let class_responds: bool = msg_send![prefs_cls, respondsToSelector: list_sel];
            let inst_responds: bool = msg_send![prefs, respondsToSelector: set_sel];
            if !class_responds || !inst_responds {
                continue;
            }
            let features: *mut AnyObject = prefs_cls.send_message(list_sel, ());
            if features.is_null() {
                continue;
            }
            let is_array: bool = msg_send![features, isKindOfClass: array_cls];
            if !is_array {
                continue;
            }
            let count: usize = msg_send![features, count];
            for idx in 0..count {
                let feature: *mut AnyObject = msg_send![features, objectAtIndex: idx];
                if feature.is_null() {
                    continue;
                }
                let has_key: bool = msg_send![feature, respondsToSelector: sel!(key)];
                if !has_key {
                    continue;
                }
                let key_obj: *mut AnyObject = msg_send![feature, key];
                if key_obj.is_null() {
                    continue;
                }
                let is_str: bool = msg_send![key_obj, isKindOfClass: string_cls];
                if !is_str {
                    continue;
                }
                let key_str: &NSString = &*(key_obj as *const NSString);
                if key_str.to_string() == target_key {
                    let (): () = prefs.send_message(set_sel, (Bool::NO, feature));
                    return true;
                }
            }
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wkpreferences_120hz_unlock_selectors_and_toggle() {
        let Some(prefs_cls) = AnyClass::get(c"WKPreferences") else {
            return;
        };
        let has_features: bool =
            unsafe { msg_send![prefs_cls, respondsToSelector: sel!(_features)] };
        let has_experimental: bool =
            unsafe { msg_send![prefs_cls, respondsToSelector: sel!(_experimentalFeatures)] };
        assert!(
            has_features || has_experimental,
            "WKPreferences should expose _features or _experimentalFeatures on macOS"
        );
        let has_set_feature: bool = unsafe {
            msg_send![
                prefs_cls,
                instancesRespondToSelector: sel!(_setEnabled:forFeature:)
            ]
        };
        let has_set_experimental: bool = unsafe {
            msg_send![
                prefs_cls,
                instancesRespondToSelector: sel!(_setEnabled:forExperimentalFeature:)
            ]
        };
        assert!(
            has_set_feature || has_set_experimental,
            "WKPreferences instances should expose _setEnabled:forFeature:"
        );

        if MainThreadMarker::new().is_some() {
            unsafe {
                let raw: *mut AnyObject = msg_send![prefs_cls, alloc];
                let prefs: *mut AnyObject = msg_send![raw, init];
                assert!(!prefs.is_null());
                assert!(disable_60fps_cap_on_preferences(&*prefs));
            }
        }
    }

    #[test]
    fn appkit_activation_selectors_exist() {
        let app_cls = AnyClass::get(c"NSApplication").expect("NSApplication class");
        let win_cls = AnyClass::get(c"NSWindow").expect("NSWindow class");
        let has_activate: bool =
            unsafe { msg_send![app_cls, instancesRespondToSelector: sel!(activate)] };
        let app_ok: bool = unsafe {
            msg_send![
                app_cls,
                instancesRespondToSelector: sel!(activateIgnoringOtherApps:)
            ]
        };
        let win_ok: bool = unsafe {
            msg_send![
                win_cls,
                instancesRespondToSelector: sel!(makeKeyAndOrderFront:)
            ]
        };
        assert!(has_activate || app_ok);
        assert!(win_ok);
    }

    #[test]
    fn floating_collection_behavior_and_rounded_window_configuration() {
        use objc2_app_kit::NSBackingStoreType;
        use objc2_foundation::{NSPoint, NSRect, NSSize};

        let behavior = floating_collection_behavior();
        assert!(behavior.contains(NSWindowCollectionBehavior::CanJoinAllSpaces));
        assert!(behavior.contains(NSWindowCollectionBehavior::FullScreenAuxiliary));
        assert!(!behavior.contains(NSWindowCollectionBehavior::Stationary));
        assert!(behavior.contains(NSWindowCollectionBehavior::IgnoresCycle));

        assert!(should_run_focus_follow_up(2, 2, true, false));
        assert!(!should_run_focus_follow_up(2, 3, true, false));
        assert!(!should_run_focus_follow_up(2, 2, false, false));
        assert!(!should_run_focus_follow_up(2, 2, true, true));

        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };

        let hud_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(360.0, 56.0)),
                NSWindowStyleMask::Borderless,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        configure_floating_rounded_ns_window(&hud_win, Some(16.0));
        assert_eq!(hud_win.animationBehavior(), NSWindowAnimationBehavior::None);
        assert_eq!(hud_win.collectionBehavior(), behavior);
        assert!(!hud_win.isOpaque());
        assert!(hud_win.hasShadow());

        let content_view = hud_win.contentView().expect("hud contentView");
        unsafe {
            let layer: *mut AnyObject = msg_send![&*content_view, layer];
            assert!(!layer.is_null(), "contentView must be layer-backed");
            let radius: f64 = msg_send![layer, cornerRadius];
            let masks: bool = msg_send![layer, masksToBounds];
            assert!(
                (radius - 16.0).abs() < 0.01,
                "expected radius 16, got {radius}"
            );
            assert!(masks, "contentView.layer must clip to bounds");
            let has_curve: bool = msg_send![layer, respondsToSelector: sel!(cornerCurve)];
            if has_curve {
                let curve: *const NSString = msg_send![layer, cornerCurve];
                assert!(!curve.is_null());
                assert_eq!((*curve).to_string(), "circular");
            }
        }

        // Calling again must be idempotent, and pin windows (corner_radius = None) also work.
        configure_floating_rounded_ns_window(&hud_win, Some(16.0));
        assert_eq!(hud_win.collectionBehavior(), behavior);

        let pin_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(300.0, 200.0)),
                NSWindowStyleMask::Borderless,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        configure_floating_rounded_ns_window(&pin_win, None);
        assert_eq!(pin_win.animationBehavior(), NSWindowAnimationBehavior::None);
        assert_eq!(pin_win.collectionBehavior(), behavior);
        assert!(!pin_win.isOpaque());
        assert!(pin_win.hasShadow());
    }

    #[test]
    fn traffic_light_keeper_aligns_editor_and_preferences_windows() {
        use objc2::ClassType;
        use objc2_app_kit::{NSBackingStoreType, NSWindowTitleVisibility};
        use objc2_foundation::{NSPoint, NSRect, NSSize};

        let Some(mtm) = MainThreadMarker::new() else {
            let _ = GazeTrafficLightKeeper::class();
            return;
        };

        // Editor window: 48px single-row toolbar -> center_y = 24pt, left = 16pt.
        let editor_mask = NSWindowStyleMask::Titled
            | NSWindowStyleMask::Closable
            | NSWindowStyleMask::Miniaturizable
            | NSWindowStyleMask::Resizable
            | NSWindowStyleMask::FullSizeContentView;
        let editor_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(960.0, 620.0)),
                editor_mask,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        editor_win.setTitlebarAppearsTransparent(true);
        editor_win.setTitleVisibility(NSWindowTitleVisibility::Hidden);
        editor_win.layoutIfNeeded();
        assert!(install_traffic_light_keeper_on_window(
            mtm,
            &editor_win,
            48.0,
            16.0
        ));
        let close_btn = editor_win
            .standardWindowButton(NSWindowButton::CloseButton)
            .expect("editor close");
        let btn_in_win = close_btn.convertRect_toView(close_btn.bounds(), None);
        let center_y =
            editor_win.frame().size.height - (btn_in_win.origin.y + btn_in_win.size.height / 2.0);
        assert!(
            (center_y - 24.0).abs() <= 0.5,
            "expected editor center_y ~24pt, got {center_y}"
        );
        assert!((btn_in_win.origin.x - 16.0).abs() <= 0.5);

        // Preferences window: two-row header, top title strip 34pt -> center_y = 17pt, left = 14pt;
        // must survive programmatic setSize() height changes on tab switches.
        let prefs_mask = NSWindowStyleMask::Titled
            | NSWindowStyleMask::Closable
            | NSWindowStyleMask::Miniaturizable
            | NSWindowStyleMask::FullSizeContentView;
        let prefs_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(500.0, 504.0)),
                prefs_mask,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        prefs_win.setTitlebarAppearsTransparent(true);
        prefs_win.setTitleVisibility(NSWindowTitleVisibility::Hidden);
        prefs_win.layoutIfNeeded();
        assert!(install_traffic_light_keeper_on_window(
            mtm, &prefs_win, 34.0, 14.0
        ));
        prefs_win.setFrame_display(
            NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(500.0, 380.0)),
            false,
        );
        prefs_win.layoutIfNeeded();
        let prefs_close = prefs_win
            .standardWindowButton(NSWindowButton::CloseButton)
            .expect("prefs close");
        let p_in_win = prefs_close.convertRect_toView(prefs_close.bounds(), None);
        let p_center_y =
            prefs_win.frame().size.height - (p_in_win.origin.y + p_in_win.size.height / 2.0);
        assert!(
            (p_center_y - 17.0).abs() <= 0.5,
            "expected prefs center_y ~17pt after tab resize, got {p_center_y}"
        );
        assert!((p_in_win.origin.x - 14.0).abs() <= 0.5);
    }

    #[test]
    fn window_offscreen_heal_and_space_rebind() {
        use objc2_app_kit::NSBackingStoreType;

        let screens = vec![
            (
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(1440.0, 900.0)),
                NSRect::new(NSPoint::new(0.0, 48.0), NSSize::new(1440.0, 828.0)),
            ),
            (
                NSRect::new(NSPoint::new(1440.0, 0.0), NSSize::new(1920.0, 1080.0)),
                NSRect::new(NSPoint::new(1440.0, 0.0), NSSize::new(1920.0, 1055.0)),
            ),
        ];

        // Regular Editor window visible on primary display -> untouched.
        let on_primary = NSRect::new(NSPoint::new(200.0, 160.0), NSSize::new(960.0, 620.0));
        assert!(heal_window_frame_for_screens(
            on_primary,
            &screens,
            NSPoint::new(400.0, 500.0),
            true
        )
        .is_none());

        // Stranded Editor window on disconnected display -> centered on cursor's secondary display.
        let disconnected = NSRect::new(NSPoint::new(4000.0, 200.0), NSSize::new(960.0, 620.0));
        let healed = heal_window_frame_for_screens(
            disconnected,
            &screens,
            NSPoint::new(2200.0, 600.0),
            true,
        )
        .expect("off-screen editor should be healed");
        assert!(healed.origin.x >= 1440.0 && healed.origin.x + healed.size.width <= 3360.0);
        assert!(healed.origin.y >= 0.0 && healed.origin.y + healed.size.height <= 1055.0);

        // Regular window whose titlebar drifted below visible bottom -> healed.
        let buried_top = NSRect::new(NSPoint::new(200.0, -560.0), NSSize::new(960.0, 620.0));
        assert!(heal_window_frame_for_screens(
            buried_top,
            &screens,
            NSPoint::new(400.0, 500.0),
            true
        )
        .is_some());

        // Floating HUD visible on secondary display -> untouched; off-screen -> healed.
        let hud_on_sec = NSRect::new(NSPoint::new(2800.0, 100.0), NSSize::new(290.0, 202.0));
        assert!(heal_window_frame_for_screens(
            hud_on_sec,
            &screens,
            NSPoint::new(2900.0, 200.0),
            false
        )
        .is_none());
        let hud_off = NSRect::new(NSPoint::new(-600.0, 100.0), NSSize::new(290.0, 202.0));
        assert!(heal_window_frame_for_screens(
            hud_off,
            &screens,
            NSPoint::new(400.0, 500.0),
            false
        )
        .is_some());

        // Empty screen list -> no-op.
        assert!(heal_window_frame_for_screens(
            disconnected,
            &[],
            NSPoint::new(0.0, 0.0),
            true
        )
        .is_none());

        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };
        let floating_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(360.0, 56.0)),
                NSWindowStyleMask::Borderless,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        let expected_floating = floating_collection_behavior();
        floating_win.setCollectionBehavior(expected_floating);
        rebind_window_to_active_space(&floating_win, false);
        assert_eq!(floating_win.collectionBehavior(), expected_floating);
        floating_win.orderOut(None);

        let editor_win = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                mtm.alloc(),
                NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(960.0, 620.0)),
                NSWindowStyleMask::Titled | NSWindowStyleMask::Closable,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        let orig_editor = editor_win.collectionBehavior();
        rebind_window_to_active_space(&editor_win, true);
        assert_eq!(editor_win.collectionBehavior(), orig_editor);
        editor_win.orderOut(None);
    }
}
