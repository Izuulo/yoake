// WallpaperPanel's entry actions: the right-click menu on a tile, Open containing folder, and Move to trash (with
// its confirmation card, WallpaperTrashConfirm). Kept apart from wallpaper_panel.cpp, which only calls in here.

#include "config/config_service.h"
#include "core/input/keybind_matcher.h"
#include "core/log.h"
#include "i18n/i18n.h"
#include "net/url_open.h"
#include "render/scene/input_area.h"
#include "render/scene/input_dispatcher.h"
#include "shell/panel/panel_manager.h"
#include "shell/wallpaper/panel/wallpaper_panel.h"
#include "shell/wallpaper/panel/wallpaper_trash_confirm.h"
#include "system/process.h"
#include "ui/builders.h"
#include "ui/controls/button.h"
#include "ui/controls/context_menu_popup.h"
#include "ui/controls/input.h"
#include "ui/controls/virtual_grid_view.h"
#include "ui/style.h"

#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <vector>

namespace {

  constexpr Logger kLog("wp-panel");

  constexpr std::int32_t kEntryMenuOpenFolder = 1;
  constexpr std::int32_t kEntryMenuTrash = 2;

  bool isInside(const Node* node, const Node* ancestor) {
    if (node == nullptr || ancestor == nullptr) {
      return false;
    }
    for (const Node* p = node->parent(); p != nullptr; p = p->parent()) {
      if (p == ancestor) {
        return true;
      }
    }
    return false;
  }

} // namespace

std::unique_ptr<Node> WallpaperPanel::buildOpenFolderButton(float scale) {
  return ui::button({
      .glyph = "folder-open",
      .glyphSize = Style::fontSizeBody * scale,
      .variant = ButtonVariant::Default,
      .tooltip = i18n::tr("wallpaper.panel.open-folder"),
      .minWidth = Style::controlHeightSm * scale,
      .minHeight = Style::controlHeightSm * scale,
      .padding = Style::spaceXs * scale,
      .styleRadius = Style::radiusMd,
      .styleRadiusScale = scale,
      .onClick = [this] { openFolder(activeDirectoryForSelection()); },
  });
}

std::unique_ptr<Node> WallpaperPanel::buildTrashConfirm(float scale) {
  m_trashConfirm = std::make_unique<WallpaperTrashConfirm>(
      WallpaperTrashConfirm::Host{
          .animations = [this] { return m_animations; },
          .onTrashed = [this](const std::string& path) { afterTrash(path); },
          .restoreFocus =
              [this](InputArea* saved) {
                InputArea* back = saved;
                if (back == nullptr || !isInside(back, m_rootLayout)) {
                  back = m_grid != nullptr ? m_grid->focusArea() : nullptr;
                }
                PanelManager::instance().inputDispatcher().setFocus(back);
              },
          .redraw =
              [this] {
                m_dirty = true;
                PanelManager::instance().refresh();
              },
      }
  );
  return m_trashConfirm->build(scale);
}

void WallpaperPanel::layoutTrashConfirm(Renderer& renderer, float width, float height) {
  if (m_trashConfirm != nullptr) {
    m_trashConfirm->layout(renderer, width, height);
  }
}

void WallpaperPanel::resetEntryActions() {
  closeEntryMenu();
  if (m_trashConfirm != nullptr) {
    m_trashConfirm->reset();
  }
  m_pendingSelectionIndex.reset();
}

bool WallpaperPanel::handleTrashConfirmKey(std::uint32_t sym, std::uint32_t modifiers, bool repeat) {
  return m_trashConfirm != nullptr && m_trashConfirm->handleKey(sym, modifiers, repeat);
}

bool WallpaperPanel::handleEntryActionKey(std::uint32_t sym, std::uint32_t modifiers) {
  if (!KeybindMatcher::matches(KeybindAction::Delete, sym, modifiers)) {
    return false;
  }
  // In the filter field, Delete edits its text.
  if (m_filterInput != nullptr
      && m_filterInput->inputArea() != nullptr
      && m_filterInput->inputArea()->focused()
      && !m_filterInput->value().empty()) {
    return false;
  }
  if (hasVisibleSelection() && !m_visibleEntries[m_selectedVisibleIndex].isDir) {
    const WallpaperEntry entry = m_visibleEntries[m_selectedVisibleIndex];
    openTrashConfirm(entry);
  }
  return true;
}

void WallpaperPanel::applyPendingSelection() {
  if (m_scanPending || !m_pendingSelectionIndex.has_value()) {
    return;
  }
  const std::size_t wanted = *m_pendingSelectionIndex;
  m_pendingSelectionIndex.reset();
  if (!m_visibleEntries.empty()) {
    selectVisibleIndex(std::min(wanted, m_visibleEntries.size() - 1));
  }
}

void WallpaperPanel::openFolder(const std::filesystem::path& dir) {
  if (dir.empty()) {
    return;
  }
  if (!process::runAsync({"xdg-open", dir.c_str()})) {
    kLog.warn("failed to open wallpaper folder {}", dir.string());
    return;
  }
  PanelManager::instance().close();
}

void WallpaperPanel::openTrashConfirm(const WallpaperEntry& entry) {
  if (entry.isDir || m_config == nullptr || m_trashConfirm == nullptr || m_trashConfirm->isOpen()) {
    return;
  }
  auto& dispatcher = PanelManager::instance().inputDispatcher();
  m_trashConfirm->open(entry, dispatcher.focusedArea());
  if (m_trashConfirm->isOpen() && m_trashConfirm->focusTarget() != nullptr) {
    dispatcher.setFocus(m_trashConfirm->focusTarget());
  }
}

void WallpaperPanel::afterTrash(const std::string& path) {
  if (m_config != nullptr && m_config->isWallpaperFavorite(path)) {
    m_config->removeWallpaperFavorite(path);
  }
  if (m_scanner != nullptr) {
    m_scanner->invalidate();
  }
  if (m_rootLayout == nullptr) {
    return; // closed meanwhile: the next open rescans
  }
  if (hasVisibleSelection()) {
    m_pendingSelectionIndex = m_selectedVisibleIndex;
  }
  refreshVisibleEntries();
  resetSelection();
  rebindGrid();
  syncBrowseChrome();
  m_dirty = true;
  PanelManager::instance().refresh();
}

void WallpaperPanel::closeEntryMenu() {
  if (m_entryMenu != nullptr && m_entryMenu->isOpen()) {
    m_entryMenu->close();
  }
}

void WallpaperPanel::openEntryMenu(std::size_t index, float anchorX, float anchorY) {
  if (index >= m_visibleEntries.size()) {
    return;
  }
  const WallpaperEntry entry = m_visibleEntries[index];

  WaylandConnection* wl = PanelManager::instance().wayland();
  RenderContext* rc = PanelManager::instance().renderContext();
  if (wl == nullptr || rc == nullptr) {
    return;
  }
  const auto parentCtx = PanelManager::instance().fallbackPopupParentContext();
  if (!parentCtx.has_value()) {
    return;
  }
  if (m_entryMenu == nullptr) {
    m_entryMenu = std::make_unique<ContextMenuPopup>(*wl, *rc);
  }

  std::vector<ContextMenuControlEntry> entries;
  entries.push_back(
      ContextMenuControlEntry{
          .id = kEntryMenuOpenFolder,
          .label = i18n::tr("wallpaper.panel.context-menu.open-folder"),
          .glyph = "folder-open",
      }
  );
  if (!entry.isDir) {
    entries.push_back(ContextMenuControlEntry{.separator = true});
    entries.push_back(
        ContextMenuControlEntry{
            .id = kEntryMenuTrash,
            .label = i18n::tr("wallpaper.panel.context-menu.trash"),
            .glyph = "trash",
            .shortcut = std::string("Del"),
            .destructive = true,
        }
    );
  }

  const float scale = contentScale();
  if (m_config != nullptr) {
    m_entryMenu->setShadowConfig(m_config->config().shell.shadow);
  }
  PanelManager::instance().beginAttachedPopup(parentCtx->surface);
  PanelManager::instance().setActivePopup(m_entryMenu.get());

  m_entryMenu->setOnDismissed([parentSurface = parentCtx->surface] {
    PanelManager::instance().clearActivePopup();
    PanelManager::instance().endAttachedPopup(parentSurface);
  });

  m_entryMenu->setOnActivate([this, entry](const ContextMenuControlEntry& item) {
    if (item.id == kEntryMenuOpenFolder) {
      // A folder tile opens itself; a wallpaper opens the folder it sits in, or shows the file it stands for.
      if (!entry.isDir && !entry.revealPath.empty() && net::revealFile(entry.revealPath)) {
        PanelManager::instance().close();
      } else {
        openFolder(entry.isDir ? entry.absPath : entry.absPath.parent_path());
      }
    } else if (item.id == kEntryMenuTrash) {
      openTrashConfirm(entry);
    }
  });

  const float inset = std::round(std::max(4.0F, Style::spaceXs * scale));
  const auto ax = static_cast<std::int32_t>(std::round(anchorX - inset));
  const auto ay = static_cast<std::int32_t>(std::round(anchorY - inset));
  const auto side = static_cast<std::int32_t>(std::round(inset * 2.0F));

  m_entryMenu->open(
      ContextMenuPopupRequest{
          .entries = std::move(entries),
          .minMenuWidth = 220.0F * scale,
          .maxMenuWidth = Style::menuAutoMaxWidth * scale,
          .maxVisible = 12,
          .anchor =
              PopupAnchorRect{
                  .x = ax,
                  .y = ay,
                  .width = std::max(1, side),
                  .height = std::max(1, side),
              },
          .parent = PopupSurfaceParent{
              .attach = parentCtx->attach,
              .output = parentCtx->output,
          },
      }
  );
}
