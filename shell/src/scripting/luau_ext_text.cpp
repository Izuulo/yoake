// noctalia.ext.measureText (see luau_ext.h).

#include "config/toml.h"
#include "core/deferred_call.h"
#include "lua.h"
#include "lualib.h"
#include "render/core/renderer.h"
#include "render/text/cairo_text_renderer.h"
#include "render/text/system_font.h"
#include "scripting/luau_ext.h"
#include "scripting/script_api_context.h"
#include "ui/style.h"

#include <mutex>
#include <optional>
#include <string>
#include <string_view>

namespace scripting::ext {
  namespace {

    // The system font family, which only the main thread may resolve; refreshed there when a host starts.
    std::mutex g_systemFamilyMutex;
    std::string g_systemFamily;

    std::string systemFamily() {
      std::scoped_lock lock(g_systemFamilyMutex);
      return g_systemFamily.empty() ? std::string("sans-serif") : g_systemFamily;
    }

    std::optional<FontWeight> parseWeight(std::string_view token) {
      if (token == "thin") {
        return FontWeight::Thin;
      }
      if (token == "light") {
        return FontWeight::Light;
      }
      if (token == "normal") {
        return FontWeight::Normal;
      }
      if (token == "medium") {
        return FontWeight::Medium;
      }
      if (token == "semibold") {
        return FontWeight::SemiBold;
      }
      if (token == "bold") {
        return FontWeight::Bold;
      }
      if (token == "heavy") {
        return FontWeight::Heavy;
      }
      return std::nullopt;
    }

    // A measuring-only renderer per script worker thread: measure() needs no GL context, but isn't thread-safe.
    CairoTextRenderer& threadRenderer() {
      thread_local CairoTextRenderer renderer;
      thread_local const bool initialized = (renderer.initialize(nullptr, nullptr), true);
      (void)initialized;
      return renderer;
    }

    // noctalia.ext.measureText(text, { fontSize, fontWeight, fontFamily }?) -> width, height
    int ext_measureText(lua_State* L) {
      size_t len = 0;
      const char* text = luaL_checklstring(L, 1, &len);
      double fontSize = static_cast<double>(Style::fontSizeBody);
      TextFont font;
      std::string family;
      if (!lua_isnoneornil(L, 2)) {
        luaL_checktype(L, 2, LUA_TTABLE);
        lua_getfield(L, 2, "fontSize");
        if (!lua_isnil(L, -1)) {
          fontSize = luaL_checknumber(L, -1);
        }
        lua_pop(L, 1);
        lua_getfield(L, 2, "fontWeight");
        if (!lua_isnil(L, -1)) {
          const auto weight = parseWeight(luaL_checkstring(L, -1));
          if (!weight.has_value()) {
            luaL_error(L, "noctalia.ext.measureText: unknown fontWeight '%s'", lua_tostring(L, -1));
          }
          font.weight = *weight;
        }
        lua_pop(L, 1);
        lua_getfield(L, 2, "fontFamily");
        if (!lua_isnil(L, -1)) {
          family = luaL_checkstring(L, -1);
        }
        lua_pop(L, 1);
      }
      if (!(fontSize > 0.0)) {
        luaL_error(L, "noctalia.ext.measureText: fontSize must be positive");
      }

      // Labels in plugin panels and layers: the shell font (shell.font_family, else the system font), sized by
      // accessibility.font_scale.
      double textScale = 1.0;
      if (auto* host = hostFor(L); host != nullptr) {
        if (const auto config = host->api().configSnapshot(); config != nullptr) {
          textScale = config->at_path("accessibility.font_scale").value_or(1.0);
          if (family.empty()) {
            family = config->at_path("shell.font_family").value_or(std::string{});
          }
        }
      }
      if (family.empty()) {
        family = systemFamily();
      }
      font.family = std::move(family);

      const auto metrics = threadRenderer().measure(
          1.0F, std::string_view(text, len), static_cast<float>(fontSize * textScale), font, 0.0F, 1
      );
      lua_pushnumber(L, metrics.width);
      lua_pushnumber(L, metrics.bottom - metrics.top);
      return 2;
    }

  } // namespace

  void refreshSystemFontFamily() {
    DeferredCall::callLater([] {
      std::string family = text::resolveFontFamily({});
      std::scoped_lock lock(g_systemFamilyMutex);
      g_systemFamily = std::move(family);
    });
  }

  void registerText(lua_State* L) {
    lua_pushcfunction(L, ext_measureText, "measureText");
    lua_setfield(L, -2, "measureText");
  }

} // namespace scripting::ext
