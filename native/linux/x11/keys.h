#pragma once

#include <QString>
#include <xkbcommon/xkbcommon.h>
#include <xkbcommon/xkbcommon-keysyms.h>

namespace gxde::platform::detail {
// One fixed action per wire name. Never parse a modifier list, sequence or raw keycode.
struct X11Key {
    const char *name;
    xkb_keysym_t symbol;
    xkb_keysym_t modifier = XKB_KEY_NoSymbol;
    bool endsLease = false;
};
inline constexpr X11Key x11Keys[] = {
    {"Return", XKB_KEY_Return}, {"Tab", XKB_KEY_Tab}, {"Escape", XKB_KEY_Escape}, {"Backspace", XKB_KEY_BackSpace},
    {"Delete", XKB_KEY_Delete}, {"Left", XKB_KEY_Left}, {"Right", XKB_KEY_Right}, {"Up", XKB_KEY_Up}, {"Down", XKB_KEY_Down},
    {"Home", XKB_KEY_Home}, {"End", XKB_KEY_End}, {"PageUp", XKB_KEY_Page_Up}, {"PageDown", XKB_KEY_Page_Down}, {"Space", XKB_KEY_space},
    {"Ctrl+C", XKB_KEY_c, XKB_KEY_Control_L}, {"Ctrl+V", XKB_KEY_v, XKB_KEY_Control_L},
    {"Alt+Tab", XKB_KEY_Tab, XKB_KEY_Alt_L, true},
};
inline const X11Key *x11Key(const QString &name)
{
    for (const auto &key : x11Keys)
        if (name == QLatin1String(key.name))
            return &key;
    return nullptr;
}
} // namespace gxde::platform::detail
