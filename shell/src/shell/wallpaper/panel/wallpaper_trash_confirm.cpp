#include "shell/wallpaper/panel/wallpaper_trash_confirm.h"

#include "core/deferred_call.h"
#include "core/input/keybind_matcher.h"
#include "core/log.h"
#include "i18n/i18n.h"
#include "notification/notifications.h"
#include "render/animation/animation_manager.h"
#include "render/core/renderer.h"
#include "render/scene/input_area.h"
#include "system/process.h"
#include "ui/builders.h"
#include "ui/controls/box.h"
#include "ui/controls/button.h"
#include "ui/controls/flex.h"
#include "ui/controls/image.h"
#include "ui/controls/label.h"
#include "ui/palette.h"
#include "ui/style.h"
#include "util/string_utils.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <numbers>
#include <string_view>
#include <utility>

namespace {

  constexpr Logger kLog("wp-panel");

  // The card's width, and how far it rises in, drops away, and shakes on failure.
  constexpr float kCardWidth = 400.0F;
  constexpr float kCardRise = 18.0F;
  constexpr float kCardDrop = 56.0F;
  constexpr float kCardShake = 9.0F;
  constexpr float kScrimAlpha = 0.55F;
  // A trash command may wait on another program (e.g. a store client unsubscribing an item).
  constexpr auto kCommandTimeout = std::chrono::seconds(90);
  constexpr auto kDescribeTimeout = std::chrono::seconds(5);

  std::string commandFor(const char* envName, const std::string& fallback, const std::string& path) {
    const char* custom = std::getenv(envName);
    const std::string base = custom != nullptr && *custom != '\0' ? std::string(custom) : fallback;
    return base.empty() ? std::string{} : base + " " + StringUtils::shellQuote(path);
  }

} // namespace

WallpaperTrashConfirm::WallpaperTrashConfirm(Host host) : m_host(std::move(host)) {}

WallpaperTrashConfirm::~WallpaperTrashConfirm() = default;

AnimationManager* WallpaperTrashConfirm::animations() const {
  return m_host.animations ? m_host.animations() : nullptr;
}

void WallpaperTrashConfirm::requestRedraw() {
  if (m_host.redraw) {
    m_host.redraw();
  }
}

std::unique_ptr<Node> WallpaperTrashConfirm::build(float scale) {
  m_scale = scale;
  // Laid out by hand in layout(). A click on the scrim cancels; the card swallows its own clicks.
  const float cardPad = Style::spaceLg * scale;
  const float innerW = (kCardWidth * scale) - (cardPad * 2.0F);
  auto overlay = ui::inputArea({
      .out = &m_overlay,
      .zIndex = 100,
      .visible = false,
      .participatesInLayout = false,
      .onClick = [this](const InputArea::PointerData& /*data*/) {
        if (!m_busy) {
          close();
        }
      },
  });
  overlay->addChild(
      ui::box({
          .out = &m_scrim,
          .fill = colorSpecFromRole(ColorRole::Scrim, kScrimAlpha),
          .styleRadius = Style::radiusXl,
          .styleRadiusScale = scale,
      })
  );

  auto cardArea = ui::inputArea({
      .out = &m_cardArea,
      .onClick = [](const InputArea::PointerData& /*data*/) {},
  });
  auto card = ui::column({
      .out = &m_card,
      .align = FlexAlign::Stretch,
      .gap = Style::spaceSm * scale,
      .padding = cardPad,
      .styleRadius = Style::radiusXl,
      .styleRadiusScale = scale,
      .configure = [scale](Flex& flex) { flex.setCardStyle(scale); },
  });
  card->addChild(
      ui::image({
          .out = &m_preview,
          .fit = ImageFit::Cover,
          .styleRadius = Style::radiusLg,
          .styleRadiusScale = scale,
          .width = innerW,
          .height = std::round(innerW * 9.0F / 16.0F),
      })
  );
  card->addChild(
      ui::label({
          .out = &m_title,
          .fontSize = Style::fontSizeTitle * scale,
          .fontWeight = FontWeight::Bold,
          .color = colorSpecFromRole(ColorRole::OnSurface),
          .maxWidth = innerW,
          .maxLines = 1,
          .ellipsize = TextEllipsize::End,
      })
  );
  card->addChild(
      ui::label({
          .out = &m_name,
          .fontSize = Style::fontSizeCaption * scale,
          .color = colorSpecFromRole(ColorRole::Primary),
          .maxWidth = innerW,
          .maxLines = 1,
          .ellipsize = TextEllipsize::Middle,
      })
  );
  card->addChild(
      ui::label({
          .out = &m_detail,
          .fontSize = Style::fontSizeCaption * scale,
          .color = colorSpecFromRole(ColorRole::OnSurfaceVariant),
          .maxWidth = innerW,
          .maxLines = 4,
      })
  );
  card->addChild(
      ui::row(
          {.align = FlexAlign::Center, .gap = Style::spaceSm * scale}, ui::spacer(),
          ui::button({
              .out = &m_cancelButton,
              .text = i18n::tr("common.actions.cancel"),
              .fontSize = Style::fontSizeBody * scale,
              .variant = ButtonVariant::Ghost,
              .minHeight = Style::controlHeightSm * scale,
              .paddingV = Style::spaceXs * scale,
              .paddingH = Style::spaceMd * scale,
              .styleRadius = Style::radiusMd,
              .styleRadiusScale = scale,
              .onClick = [this] { close(); },
          }),
          ui::button({
              .out = &m_confirmButton,
              .text = i18n::tr("wallpaper.panel.trash-confirm.action"),
              .glyph = "trash",
              .fontSize = Style::fontSizeBody * scale,
              .glyphSize = Style::fontSizeBody * scale,
              .variant = ButtonVariant::Destructive,
              .minHeight = Style::controlHeightSm * scale,
              .paddingV = Style::spaceXs * scale,
              .paddingH = Style::spaceMd * scale,
              .styleRadius = Style::radiusMd,
              .styleRadiusScale = scale,
              .onClick = [this] { confirm(); },
          })
      )
  );
  cardArea->addChild(std::move(card));
  overlay->addChild(std::move(cardArea));
  return overlay;
}

void WallpaperTrashConfirm::reset() {
  cancelAnimations();
  ++m_generation;
  m_entry.reset();
  m_busy = false;
  m_closing = false;
  m_previewPending = false;
  m_returnFocus = nullptr;
  m_overlay = nullptr;
  m_scrim = nullptr;
  m_cardArea = nullptr;
  m_card = nullptr;
  m_preview = nullptr;
  m_title = nullptr;
  m_name = nullptr;
  m_detail = nullptr;
  m_cancelButton = nullptr;
  m_confirmButton = nullptr;
}

bool WallpaperTrashConfirm::handleKey(std::uint32_t sym, std::uint32_t modifiers, bool repeat) {
  if (!m_entry.has_value()) {
    return false;
  }
  // Enter (or Delete again) confirms, Escape cancels, nothing reaches the grid behind the card.
  if (KeybindMatcher::matches(KeybindAction::Cancel, sym, modifiers)) {
    if (!m_busy) {
      close();
    }
  } else if (
      !repeat
      && (KeybindMatcher::matches(KeybindAction::Validate, sym, modifiers)
          || KeybindMatcher::matches(KeybindAction::Delete, sym, modifiers))
  ) {
    confirm();
  }
  return true;
}

void WallpaperTrashConfirm::open(const WallpaperEntry& entry, InputArea* returnFocus) {
  if (entry.isDir || m_overlay == nullptr || m_entry.has_value()) {
    return;
  }
  cancelAnimations();
  ++m_generation;
  m_entry = entry;
  m_busy = false;
  m_blocked = false;
  m_closing = false;
  m_previewPending = true;
  m_actionLabel = i18n::tr("wallpaper.panel.trash-confirm.action");

  m_title->setText(i18n::tr("wallpaper.panel.trash-confirm.title"));
  m_name->setText(entry.absPath.filename().string());
  m_detail->setText(i18n::tr("wallpaper.panel.trash-confirm.detail"));
  m_detail->setColor(colorSpecFromRole(ColorRole::OnSurfaceVariant));
  m_confirmButton->setText(m_actionLabel);
  m_confirmButton->setGlyph("trash");
  m_preview->setSaturation(1.0F);
  setBusy(false);

  m_returnFocus = returnFocus;
  m_overlay->setVisible(true);

  // Rise in with a little overshoot.
  applyProgress(0.0F);
  if (AnimationManager* anim = animations(); anim != nullptr) {
    m_animId = anim->animate(
        0.0F, 1.0F, static_cast<float>(Style::animNormal) * 1.4F, Easing::EaseOutBack,
        [this](float t) { applyProgress(t); }, [this] { m_animId = 0; }, m_overlay
    );
  } else {
    applyProgress(1.0F);
  }

  // NOCTALIA_WALLPAPER_TRASH_DESCRIBE_COMMAND (path appended) may say what the trash command will do: the first line
  // of its output names the action, the rest explains it. A non-zero exit means the wallpaper can't be trashed, and
  // its stderr says why.
  const std::string describe =
      commandFor("NOCTALIA_WALLPAPER_TRASH_DESCRIBE_COMMAND", std::string{}, entry.absPath.string());
  if (!describe.empty()) {
    process::RunOptions options;
    options.timeout = kDescribeTimeout;
    options.maxOutputBytes = 4096;
    const std::uint64_t generation = m_generation;
    const std::weak_ptr<int> alive = m_aliveToken;
    (void)process::runAsync(
        describe,
        process::RunCallbacks{
            .onExit =
                [this, alive, generation](process::RunResult result) {
                  const bool ok = static_cast<bool>(result);
                  DeferredCall::callLater([this, alive, generation, ok, out = std::move(result.out),
                                           err = std::move(result.err)] {
                    if (!alive.expired()) {
                      onDescribed(generation, ok, out, err);
                    }
                  });
                },
        },
        options
    );
  }

  requestRedraw();
}

InputArea* WallpaperTrashConfirm::focusTarget() const {
  return m_confirmButton != nullptr ? m_confirmButton->inputArea() : nullptr;
}

void WallpaperTrashConfirm::onDescribed(std::uint64_t generation, bool ok, const std::string& out, const std::string& err) {
  if (generation != m_generation || !m_entry.has_value() || m_busy || m_title == nullptr) {
    return;
  }
  if (!ok) {
    const std::string reason(StringUtils::trimView(err));
    m_blocked = true;
    m_detail->setText(reason.empty() ? i18n::tr("wallpaper.panel.trash-confirm.blocked") : reason);
    m_detail->setColor(colorSpecFromRole(ColorRole::Error));
    setBusy(false);
  } else {
    const std::string_view text = StringUtils::trimView(out);
    const std::size_t newline = text.find('\n');
    const std::string action(StringUtils::trimView(text.substr(0, newline)));
    const std::string detail(
        newline == std::string_view::npos ? std::string_view{} : StringUtils::trimView(text.substr(newline + 1))
    );
    if (!action.empty()) {
      m_actionLabel = action;
      m_confirmButton->setText(action);
      m_title->setText(i18n::tr("wallpaper.panel.trash-confirm.title-custom", "action", action));
    }
    if (!detail.empty()) {
      m_detail->setText(detail);
    }
  }
  requestRedraw();
}

void WallpaperTrashConfirm::confirm() {
  if (!m_entry.has_value() || m_busy || m_blocked || m_closing) {
    return;
  }
  setBusy(true);
  m_detail->setColor(colorSpecFromRole(ColorRole::OnSurfaceVariant));
  m_confirmButton->setText(i18n::tr("wallpaper.panel.trash-confirm.working"));
  m_confirmButton->setGlyph("hourglass");

  // The colour drains out of the preview while the command runs.
  if (AnimationManager* anim = animations(); anim != nullptr && m_preview != nullptr) {
    if (m_fxAnimId != 0) {
      anim->cancel(m_fxAnimId);
    }
    m_fxAnimId = anim->animate(
        1.0F, 0.0F, static_cast<float>(Style::animSlow) * 1.5F, Easing::EaseInOutQuad,
        [this](float v) {
          if (m_preview != nullptr) {
            m_preview->setSaturation(v);
            m_preview->setOpacity(0.55F + (0.45F * v));
          }
        },
        [this] { m_fxAnimId = 0; }, m_preview
    );
  }
  requestRedraw();

  const WallpaperEntry entry = *m_entry;
  runTrash(entry);
}

void WallpaperTrashConfirm::runTrash(const WallpaperEntry& entry) {
  const std::string path = entry.absPath.string();
  const std::string name = entry.absPath.filename().string();
  // NOCTALIA_WALLPAPER_TRASH_COMMAND (a shell command, given the path as its last word) replaces `gio trash`, for
  // wallpaper folders whose entries stand for other files. On failure its stderr is shown on the card.
  const std::string command = commandFor("NOCTALIA_WALLPAPER_TRASH_COMMAND", "gio trash", path);

  process::RunOptions options;
  options.timeout = kCommandTimeout;
  options.maxOutputBytes = 4096;
  const std::uint64_t generation = m_generation;
  const std::weak_ptr<int> alive = m_aliveToken;
  const bool launched = process::runAsync(
      command,
      process::RunCallbacks{
          .onExit =
              [this, alive, generation, path, name](process::RunResult result) {
                // Worker thread: hand the result to the main loop.
                const bool ok = static_cast<bool>(result);
                std::string reason =
                    result.timedOut ? std::string("timed out") : std::string(StringUtils::trimView(result.err));
                if (!ok && reason.empty()) {
                  reason = std::string(StringUtils::trimView(result.out));
                }
                DeferredCall::callLater([this, alive, generation, path, name, ok, reason = std::move(reason)] {
                  if (alive.expired()) {
                    return;
                  }
                  if (ok) {
                    kLog.info("moved wallpaper to trash: {}", path);
                    if (m_host.onTrashed) {
                      m_host.onTrashed(path);
                    }
                  } else {
                    kLog.warn("trash command failed: {}", reason);
                  }
                  onFinished(generation, ok, reason, name);
                });
              },
      },
      options
  );
  if (!launched) {
    onFinished(generation, false, "could not start the trash command", name);
  }
}

void WallpaperTrashConfirm::onFinished(
    std::uint64_t generation, bool ok, const std::string& reason, const std::string& name
) {
  if (generation != m_generation || !m_entry.has_value() || m_overlay == nullptr) {
    if (!ok && !m_entry.has_value()) {
      // The card is gone (panel closed): say it some other way.
      notify::error("Noctalia", i18n::tr("wallpaper.panel.trash-failed", "name", name), reason);
    }
    return;
  }

  AnimationManager* anim = animations();
  if (ok) {
    // Drop the card away, fading the scrim off the refreshed grid.
    m_closing = true;
    m_busy = false;
    cancelAnimations();
    if (anim == nullptr) {
      close();
      return;
    }
    const float scale = m_scale;
    m_animId = anim->animate(
        0.0F, 1.0F, static_cast<float>(Style::animNormal) * 1.5F, Easing::EaseInQuad,
        [this, scale](float d) {
          if (m_overlay == nullptr || m_cardArea == nullptr) {
            return;
          }
          m_overlay->setOpacity(1.0F - d);
          m_cardArea->setScale(1.0F - (0.22F * d));
          m_cardArea->setTranslate(0.0F, kCardDrop * scale * d);
          m_cardArea->setRotation(0.06F * d);
        },
        [this] {
          m_animId = 0;
          m_closing = false;
          close();
        },
        m_overlay
    );
    return;
  }

  // Failed: colour back, the reason on the card, and a shake.
  setBusy(false);
  m_confirmButton->setText(m_actionLabel);
  m_confirmButton->setGlyph("trash");
  m_detail->setText(reason.empty() ? i18n::tr("wallpaper.panel.trash-confirm.blocked") : reason);
  m_detail->setColor(colorSpecFromRole(ColorRole::Error));
  if (m_fxAnimId != 0 && anim != nullptr) {
    anim->cancel(m_fxAnimId);
    m_fxAnimId = 0;
  }
  if (m_preview != nullptr) {
    m_preview->setSaturation(1.0F);
    m_preview->setOpacity(1.0F);
  }
  if (anim != nullptr) {
    const float amplitude = kCardShake * m_scale;
    m_fxAnimId = anim->animate(
        0.0F, 1.0F, static_cast<float>(Style::animSlow), Easing::Linear,
        [this, amplitude](float s) {
          if (m_cardArea != nullptr) {
            const float x = std::sin(s * std::numbers::pi_v<float> * 6.0F) * (1.0F - s) * amplitude;
            m_cardArea->setTranslate(x, 0.0F);
          }
        },
        [this] {
          m_fxAnimId = 0;
          if (m_cardArea != nullptr) {
            m_cardArea->setTranslate(0.0F, 0.0F);
          }
        },
        m_cardArea
    );
  }
  requestRedraw();
}

void WallpaperTrashConfirm::close() {
  if (!m_entry.has_value() || m_overlay == nullptr) {
    return;
  }
  const bool dropped = m_overlay->opacity() <= 0.01F;
  const auto finish = [this] {
    m_animId = 0;
    m_closing = false;
    if (m_overlay == nullptr) {
      return;
    }
    m_overlay->setVisible(false);
    if (m_preview != nullptr) {
      m_preview->setSaturation(1.0F);
      m_preview->setOpacity(1.0F);
    }
    m_entry.reset();
    ++m_generation;
    InputArea* back = m_returnFocus;
    m_returnFocus = nullptr;
    if (m_host.restoreFocus) {
      m_host.restoreFocus(back);
    }
    requestRedraw();
  };

  cancelAnimations();
  AnimationManager* anim = animations();
  if (dropped || anim == nullptr) {
    finish();
    return;
  }
  // Sink back down.
  m_closing = true;
  m_animId = anim->animate(
      1.0F, 0.0F, static_cast<float>(Style::animNormal), Easing::EaseOutCubic, [this](float t) { applyProgress(t); },
      finish, m_overlay
  );
}

void WallpaperTrashConfirm::applyProgress(float t) {
  if (m_overlay == nullptr || m_cardArea == nullptr) {
    return;
  }
  m_overlay->setOpacity(std::clamp(t, 0.0F, 1.0F));
  m_cardArea->setScale(0.9F + (0.1F * t));
  m_cardArea->setTranslate(0.0F, (1.0F - t) * kCardRise * m_scale);
  m_cardArea->setRotation(0.0F);
}

void WallpaperTrashConfirm::setBusy(bool busy) {
  m_busy = busy;
  if (m_cancelButton != nullptr) {
    m_cancelButton->setEnabled(!busy);
  }
  if (m_confirmButton != nullptr) {
    m_confirmButton->setEnabled(!busy && !m_blocked);
  }
}

void WallpaperTrashConfirm::cancelAnimations() {
  AnimationManager* anim = animations();
  if (anim == nullptr) {
    m_animId = 0;
    m_fxAnimId = 0;
    return;
  }
  if (m_animId != 0) {
    anim->cancel(m_animId);
    m_animId = 0;
  }
  if (m_fxAnimId != 0) {
    anim->cancel(m_fxAnimId);
    m_fxAnimId = 0;
  }
}

void WallpaperTrashConfirm::layout(Renderer& renderer, float width, float height) {
  if (m_overlay == nullptr || !m_overlay->visible() || m_card == nullptr) {
    return;
  }
  m_overlay->setPosition(0.0F, 0.0F);
  m_overlay->setSize(width, height);
  m_scrim->setPosition(0.0F, 0.0F);
  m_scrim->setSize(width, height);

  if (m_previewPending && m_entry.has_value() && m_preview != nullptr) {
    m_previewPending = false;
    (void)m_preview->setSourceFile(
        renderer, m_entry->absPath.string(), {.targetSize = static_cast<int>(std::round(m_preview->width()))}
    );
  }

  const float cardW = std::min(kCardWidth * m_scale, std::max(0.0F, width - (Style::spaceLg * m_scale * 2.0F)));
  LayoutConstraints constraints = LayoutConstraints::unconstrained();
  constraints.setExactWidth(cardW);
  const LayoutSize size = m_card->measure(renderer, constraints);
  m_card->arrange(renderer, LayoutRect{.x = 0.0F, .y = 0.0F, .width = cardW, .height = size.height});
  m_cardArea->setSize(cardW, size.height);
  m_cardArea->setPosition(std::round((width - cardW) * 0.5F), std::round((height - size.height) * 0.5F));
}
