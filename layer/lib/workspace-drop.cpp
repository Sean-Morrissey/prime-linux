// hyprbars consumes both mouse events before Lua keybinds see them. Listen to
// completed compositor moves instead. Never change the layout inside dragEnd.
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/supplementary/executor/Executor.hpp>
#include <hyprland/src/desktop/state/LayerState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>

static CHyprSignalListener motion, ended;
static PHLWINDOWREF moving;

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Prime workspace drop requires matching Hyprland headers");

    auto& events = g_layoutManager->dragController()->m_events;
    motion = events.motion.listen([] {
        const auto& drag = g_layoutManager->dragController();
        const auto target = drag->target();
        moving = target && drag->mode() == MBIND_MOVE ? target->window() : nullptr;
    });
    ended = events.ended.listen([] {
        const auto window = moving.lock();
        moving.reset();
        if (!validMapped(window))
            return;
        const auto pos = g_pInputManager->getMouseCoordsInternal();
        for (const auto& bar : Desktop::layerState()->layers()) {
            if (!bar->mapped() || bar->m_namespace != "waybar" || !bar->m_geometry.containsPoint(pos))
                continue;
            // Only numbers cross the shell boundary. Resolve the exact button
            // out of process, so a slow accessibility bus cannot stall input.
            Config::Supplementary::executor()->spawnRaw(std::format(
                R"("$HOME/.local/share/prime-linux/layer/bin/prime-bar" --drop {} {} {:#x} {:x})",
                int(std::floor(pos.x)), int(std::floor(pos.y)), reinterpret_cast<uintptr_t>(window.get()),
                window->metadata().stableID()));
            break;
        }
    });
    return {"prime-workspace-drop", "Move windows onto workspace buttons", "Prime Linux", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    motion.reset();
    ended.reset();
    moving.reset();
}
