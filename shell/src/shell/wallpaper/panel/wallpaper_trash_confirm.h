#pragma once

#include "shell/wallpaper/panel/wallpaper_scanner.h"

#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <string>

class AnimationManager;
class Box;
class Button;
class Flex;
class Image;
class InputArea;
class Label;
class Node;
class Renderer;

// Move-to-trash for the wallpaper panel: a confirmation card drawn over the whole panel (scrim behind it) that runs
// the trash command and animates the outcome. The panel adds the node build() returns to its root, forwards layout
// and keys, and resets it on close.
class WallpaperTrashConfirm {
public:
  struct Host {
    std::function<AnimationManager*()> animations;
    // The wallpaper at `path` is gone (the panel unfavourites it and rescans). Also called after the panel closed.
    std::function<void(const std::string& path)> onTrashed;
    // The card closed: give the keyboard back, to `saved` (focused when it opened) if it still exists.
    std::function<void(InputArea* saved)> restoreFocus;
    std::function<void()> redraw;
  };

  explicit WallpaperTrashConfirm(Host host);
  ~WallpaperTrashConfirm();

  std::unique_ptr<Node> build(float scale);
  // The panel closed: drop the card and its node pointers. A trash still running finishes on its own.
  void reset();

  [[nodiscard]] bool isOpen() const noexcept { return m_entry.has_value(); }
  void open(const WallpaperEntry& entry, InputArea* returnFocus);
  // Where the keyboard goes while the card is up (its confirm button).
  [[nodiscard]] InputArea* focusTarget() const;
  // While the card is up it is modal: every key stops here.
  bool handleKey(std::uint32_t sym, std::uint32_t modifiers, bool repeat);
  void layout(Renderer& renderer, float width, float height);

private:
  void close();
  void confirm();
  void runTrash(const WallpaperEntry& entry);
  void onFinished(std::uint64_t generation, bool ok, const std::string& reason, const std::string& name);
  void onDescribed(std::uint64_t generation, bool ok, const std::string& out, const std::string& err);
  void applyProgress(float t);
  void setBusy(bool busy);
  void cancelAnimations();
  void requestRedraw();
  [[nodiscard]] AnimationManager* animations() const;

  Host m_host;
  float m_scale = 1.0F;

  InputArea* m_overlay = nullptr;
  Box* m_scrim = nullptr;
  InputArea* m_cardArea = nullptr;
  Flex* m_card = nullptr;
  Image* m_preview = nullptr;
  Label* m_title = nullptr;
  Label* m_name = nullptr;
  Label* m_detail = nullptr;
  Button* m_cancelButton = nullptr;
  Button* m_confirmButton = nullptr;

  // The wallpaper being confirmed; set while the card is up.
  std::optional<WallpaperEntry> m_entry;
  std::string m_actionLabel;
  bool m_busy = false;
  bool m_blocked = false;
  bool m_closing = false;
  bool m_previewPending = false;
  std::uint64_t m_generation = 0;
  std::uint32_t m_animId = 0;
  std::uint32_t m_fxAnimId = 0;
  InputArea* m_returnFocus = nullptr;
  // Async command results land on the main loop after the panel may be gone.
  std::shared_ptr<int> m_aliveToken = std::make_shared<int>(0);
};
