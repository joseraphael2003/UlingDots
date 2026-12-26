#include <array>
#include <stdexcept>
#include <string>
#include <vector>

#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/protocols/InputCapture.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/xwayland/XWayland.hpp>

namespace {
    using HandleClientMessageFn = void (*)(CXWM*, xcb_client_message_event_t*);

    // _NET_WM_MOVERESIZE directions. 0-7 are the resize edges, clockwise from the top left.
    constexpr std::array RESIZE_EDGES = {
        Layout::CORNER_TOPLEFT,     Layout::CORNER_TOP,    Layout::CORNER_TOPRIGHT,   Layout::CORNER_RIGHT,
        Layout::CORNER_BOTTOMRIGHT, Layout::CORNER_BOTTOM, Layout::CORNER_BOTTOMLEFT, Layout::CORNER_LEFT,
    };
    constexpr uint32_t DIRECTION_MOVE   = 8;
    constexpr uint32_t DIRECTION_CANCEL = 11;

    // One private Hyprland member is needed. Explicit instantiation may name it, which
    // avoids redefining `private` for every header.
    template <typename Tag, auto Member>
    struct SExpose {
        friend auto member(Tag) {
            return Member;
        }
    };
    struct SWindowForXID {
        friend auto member(SWindowForXID);
    };
    template struct SExpose<SWindowForXID, &CXWM::windowForXID>;

    // The drag this plugin started. Weak references only, empty when there is none.
    struct SDrag {
        WP<Layout::ITarget>    target;
        PHLWINDOWREF           window;
        WP<CWLSurfaceResource> surface;
    };

    HANDLE              g_handle = nullptr;
    CFunctionHook*      g_hook   = nullptr;
    CHyprSignalListener g_buttonListener;
    CHyprSignalListener g_dragEndListener;
    SDrag               g_drag;

    void guarded(auto&& fn) noexcept {
        try {
            fn();
        } catch (...) {} // nothing useful can be done here, and Hyprland must not see it
    }

    bool ownDragRunning() {
        const auto TARGET = g_layoutManager->dragController()->target();
        return TARGET && TARGET == g_drag.target.lock();
    }

    PHLWINDOW windowFor(CXWM* xwm, xcb_window_t xid) {
        const auto XSURF   = (xwm->*member(SWindowForXID{}))(xid);
        const auto SURFACE = XSURF ? XSURF->m_surface.lock() : nullptr;
        if (!SURFACE || XSURF->m_overrideRedirect)
            return nullptr;

        for (const auto& w : Desktop::windowState()->windows()) {
            if (w->wlSurface() && w->wlSurface()->resource() == SURFACE)
                return w;
        }
        return nullptr;
    }

    // Hyprland swallows the release that ends a drag. Pass it on now, before Hyprland ends the drag:
    // whatever reacts to that may move pointer focus away from the app.
    void onButton(const IPointer::SButtonEvent& e, const Event::SCallbackInfo& info) {
        if (e.state != WL_POINTER_BUTTON_STATE_RELEASED || !ownDragRunning())
            return;

        // In these cases the release goes elsewhere and does not end the drag.
        if (info.cancelled || PROTO::inputCapture->isCaptured() || g_pInputManager->getClickMode() != CLICKMODE_DEFAULT)
            return;

        const auto SURFACE = g_drag.surface.lock();
        if (!SURFACE || g_pSeatManager->m_state.pointerFocus.lock() != SURFACE)
            return;

        // Hyprland drops a release the app has no matching press for. That covers presses taken by a bind or
        // hotkey, and Hyprland's own second release with binds:pass_mouse_when_bound.
        g_pSeatManager->sendPointerButton(e.timeMs, e.button, e.state);
        g_pSeatManager->sendPointerFrame();
    }

    void startDrag(const PHLWINDOW& window, uint32_t direction) {
        if (!window->mapped() || window->isHidden() || !g_pInputManager->hasHeldButtons() || g_layoutManager->dragController()->target())
            return;

        const auto TARGET = window->layoutTarget();
        if (!TARGET)
            return;

        // Listeners run in the order they were added. Adding ours anew for each drag puts it behind those of
        // other plugins, so it sees whether one of them cancelled the event.
        g_buttonListener = Event::bus()->m_events.input.mouse.button.listen(
            [](const IPointer::SButtonEvent& e, Event::SCallbackInfo& info) { guarded([&] { onButton(e, info); }); });

        // No exclusive grab: like the mouse binds, and the app must keep pointer focus to get its release.
        if (direction == DIRECTION_MOVE)
            g_layoutManager->beginDragTarget(TARGET, MBIND_MOVE);
        else
            g_layoutManager->beginDragTarget(TARGET, MBIND_RESIZE, RESIZE_EDGES[direction]);

        // Hyprland may have rejected it, e.g. for a window below a fullscreen one.
        if (g_layoutManager->dragController()->target() == TARGET)
            g_drag = {.target = TARGET, .window = window, .surface = window->wlSurface()->resource()};
    }

    void onMoveResize(CXWM* xwm, const xcb_client_message_event_t& e) {
        const auto DIRECTION = e.data.data32[2];
        if (DIRECTION > DIRECTION_MOVE && DIRECTION != DIRECTION_CANCEL)
            return;

        const auto WINDOW = windowFor(xwm, e.window);
        if (!WINDOW)
            return;

        if (DIRECTION != DIRECTION_CANCEL)
            startDrag(WINDOW, DIRECTION);
        else if (ownDragRunning() && g_drag.window.lock() == WINDOW && g_drag.target->window() == WINDOW)
            g_layoutManager->endDragTarget();
    }

    bool isMoveResize(const xcb_client_message_event_t& e) {
        const auto ATOM = HYPRATOMS.find("_NET_WM_MOVERESIZE");
        return e.format == 32 && ATOM != HYPRATOMS.end() && ATOM->second != XCB_ATOM_NONE && e.type == ATOM->second;
    }

    void hkHandleClientMessage(CXWM* self, xcb_client_message_event_t* e) {
        // Outside the guard: whatever Hyprland's own handler does is not ours to change.
        reinterpret_cast<HandleClientMessageFn>(g_hook->m_original)(self, e);

        guarded([&] {
            if (isMoveResize(*e))
                onMoveResize(self, *e);
        });
    }

    void* findHandleClientMessage() {
        constexpr auto             NAME      = "CXWM::handleClientMessage(";
        constexpr auto             SIGNATURE = "CXWM::handleClientMessage(xcb_client_message_event_t*)";

        std::vector<SFunctionMatch> matches = HyprlandAPI::findFunctionsByName(g_handle, "handleClientMessage");
        std::erase_if(matches, [&](const auto& match) { return !match.demangled.starts_with(NAME); });

        if (matches.empty())
            throw std::runtime_error("[x11-titlebar-drag] CXWM::handleClientMessage not found (is nm in PATH?)");
        if (matches.size() > 1)
            throw std::runtime_error("[x11-titlebar-drag] CXWM::handleClientMessage is ambiguous");
        if (matches.front().demangled != SIGNATURE)
            throw std::runtime_error("[x11-titlebar-drag] CXWM::handleClientMessage has an unexpected signature: " + matches.front().demangled);

        return matches.front().address;
    }
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

// Throwing is how the plugin API refuses to load: Hyprland catches it, reports the text and unloads us.
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    g_handle = handle;

    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash())
        throw std::runtime_error("[x11-titlebar-drag] built for a different Hyprland, rebuild the plugin");

    PLUGIN_DESCRIPTION_INFO info = {"x11-titlebar-drag", "Lets X11 apps be moved and resized by their own title bar and edges", "UlingDots", "1.0"};

    // Goes into its global only after the last step that can fail.
    auto dragEndListener = g_layoutManager->dragController()->m_events.ended.listen([] { g_drag = {}; });

    g_hook = HyprlandAPI::createFunctionHook(handle, findHandleClientMessage(), reinterpret_cast<void*>(&hkHandleClientMessage));
    if (!g_hook || !g_hook->hook())
        throw std::runtime_error("[x11-titlebar-drag] could not hook CXWM::handleClientMessage");

    g_dragEndListener = std::move(dragEndListener);

    return info;
}

APICALL EXPORT void PLUGIN_EXIT() {
    guarded([] {
        if (g_layoutManager && ownDragRunning())
            g_layoutManager->endDragTarget();
    });

    g_buttonListener.reset();
    g_dragEndListener.reset();
    g_drag = {};

    guarded([] { HyprlandAPI::removeFunctionHook(g_handle, g_hook); });
    g_hook = nullptr;
}
