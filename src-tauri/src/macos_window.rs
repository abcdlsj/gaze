use objc2::ffi::{
    objc_getAssociatedObject, objc_setAssociatedObject, OBJC_ASSOCIATION_RETAIN_NONATOMIC,
};
use objc2::rc::Retained;
use objc2::runtime::{AnyClass, AnyObject, Bool, MessageReceiver, NSObject};
use objc2::{define_class, msg_send, sel, DefinedClass, MainThreadMarker, MainThreadOnly};
use objc2_app_kit::{
    NSApplication, NSColor, NSView, NSWindow, NSWindowAnimationBehavior, NSWindowButton,
    NSWindowCollectionBehavior, NSWindowStyleMask,
};
use objc2_foundation::{NSNotification, NSNotificationCenter, NSString};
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
/// (`pin-*`, `thumbnail`, `scroll-hud`) stay above regular desktops and native fullscreen Spaces
/// without triggering Space switches.
pub(crate) fn floating_collection_behavior() -> NSWindowCollectionBehavior {
    NSWindowCollectionBehavior::CanJoinAllSpaces
        | NSWindowCollectionBehavior::FullScreenAuxiliary
        | NSWindowCollectionBehavior::Stationary
        | NSWindowCollectionBehavior::IgnoresCycle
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
/// stealing keyboard focus from the active application.
pub fn show_window_without_focus(window: &WebviewWindow) {
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        if let Ok(raw_window) = win_handle.ns_window() {
            if !raw_window.is_null() {
                // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
                let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
                ns_window.orderFrontRegardless();
                ns_window.invalidateShadow();
                return;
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
/// `ActivationPolicy::Accessory` state.
pub fn activate_and_focus_window(window: &WebviewWindow, follow_up_ms: Option<u64>) {
    let generation = FOCUS_FOLLOW_UP_GENERATION.fetch_add(1, Ordering::AcqRel) + 1;
    let win_handle = window.clone();
    let _ = window.run_on_main_thread(move || {
        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };
        if let Ok(raw_window) = win_handle.ns_window() {
            if !raw_window.is_null() {
                // SAFETY: Valid NSWindow pointer owned by Tauri on the macOS main thread.
                let ns_window: &NSWindow = unsafe { &*(raw_window as *const NSWindow) };
                if ns_window.isMiniaturized() {
                    let _ = win_handle.unminimize();
                }
                activate_application(mtm);
                ns_window.makeKeyAndOrderFront(None);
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
                let active_and_key = is_app_active_and_window_key(mtm, ns_window);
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
        assert!(behavior.contains(NSWindowCollectionBehavior::Stationary));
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
}
