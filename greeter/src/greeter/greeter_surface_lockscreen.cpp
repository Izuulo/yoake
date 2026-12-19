// Lock-screen layout for the password step (yoake): the login screen looks like Noctalia's lock screen instead of
// the greeter's card. No avatar, user name, session picker or login button; a compact translucent box holding only
// the password field, the clock and date placed and typed like the lock screen's widgets, and status messages in a
// box of their own above the login box. Turned on by NOCTALIA_GREETER_LOCKSCREEN_LAYOUT (any value but "" or "0").
//
//   NOCTALIA_GREETER_CLOCK_Y / _DATE_Y / _LOGIN_Y   centre of the time, date and login box, as a fraction of the
//                                                   output's height (defaults 0.27, 0.33, 0.83)
//   NOCTALIA_GREETER_CLOCK_FONT / _DATE_FONT        font families for the time and date (default: the greeter's)
//
// The user picker step (several users, no default) keeps the greeter's own layout.

#include "greeter/greeter_surface.h"

#include "render/core/renderer.h"
#include "render/render_context.h"
#include "render/scene/image_node.h"
#include "render/scene/input_area.h"
#include "ui/controls/box.h"
#include "ui/controls/button.h"
#include "ui/controls/glyph.h"
#include "ui/controls/input.h"
#include "ui/controls/label.h"
#include "ui/palette.h"
#include "ui/style.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <memory>
#include <string>

namespace {

  // Noctalia's lock-screen login box: compact layout, its default opacity and radius as yoake sets them
  constexpr float kLoginBoxWidth = 480.0f;
  constexpr float kLoginBoxOpacity = 0.6f;
  constexpr float kLoginBoxRadius = 12.0f;

  bool lockscreenLayoutEnabled() {
    const char* value = std::getenv("NOCTALIA_GREETER_LOCKSCREEN_LAYOUT");
    return value != nullptr && value[0] != '\0' && std::string(value) != "0";
  }

  float envFraction(const char* name, float fallback) {
    const char* value = std::getenv(name);
    if (value == nullptr || value[0] == '\0') {
      return fallback;
    }
    char* end = nullptr;
    const float parsed = std::strtof(value, &end);
    if (end == value || !std::isfinite(parsed)) {
      return fallback;
    }
    return std::clamp(parsed, 0.0f, 1.0f);
  }

  void applyFontFromEnv(Label* label, const char* name) {
    const char* value = std::getenv(name);
    if (label != nullptr && value != nullptr && value[0] != '\0') {
      label->setFontFamily(value);
    }
  }

  void centerLabelAt(Renderer& renderer, Label* label, float ox, float sw, float centerY) {
    if (label == nullptr || !label->visible()) {
      return;
    }
    label->measure(renderer);
    label->setPosition(
        std::round(ox + (sw - label->width()) * 0.5f), std::round(centerY - label->height() * 0.5f)
    );
  }

} // namespace

void GreeterSurface::applyLockscreenLayout(float ox, float oy, float sw, float sh) {
  auto* renderer = m_renderContext;
  if (renderer == nullptr || !m_passwordVisible || !lockscreenLayoutEnabled()) {
    return;
  }

  // Only the password field stays: everything else of the card goes.
  for (Node* node : std::initializer_list<Node*>{
           m_headerUserGlyph, m_headerUserAvatar, m_formSubtitleLabel, m_backButton, m_loginButton, m_sessionSelectBox,
           m_sessionSelectIcon, m_sessionSelectLabel, m_sessionSelectGlyph, m_sessionSelectArea
       }) {
    if (node != nullptr) {
      node->setVisible(false);
    }
  }
  std::erase_if(m_focusRing, [this](const Focusable& entry) {
    return entry.area == nullptr
        || entry.area == m_sessionSelectArea
        || (m_loginButton != nullptr && entry.area == m_loginButton->inputArea())
        || (m_backButton != nullptr && entry.area == m_backButton->inputArea());
  });
  m_focusIndex = std::min<std::ptrdiff_t>(m_focusIndex, static_cast<std::ptrdiff_t>(m_focusRing.size()) - 1);

  // The login box: a compact box around the password field
  const float padding = Style::spaceLg();
  const float fieldHeight = Style::controlHeight();
  const float boxWidth = std::min(Style::scaled(kLoginBoxWidth), std::max(0.0f, sw - Style::spaceLg() * 2.0f));
  const float boxHeight = padding * 2.0f + fieldHeight;
  const float boxX = ox + std::round((sw - boxWidth) * 0.5f);
  const float boxCenterY = oy + sh * envFraction("NOCTALIA_GREETER_LOGIN_Y", 0.83f);
  const float boxY = std::round(std::clamp(boxCenterY - boxHeight * 0.5f, oy, oy + sh - boxHeight));

  const RoundedRectStyle boxStyle{
      .fill = colorForRole(ColorRole::SurfaceVariant, kLoginBoxOpacity),
      .border = colorForRole(ColorRole::Outline, kLoginBoxOpacity * 0.5f),
      .fillMode = FillMode::Solid,
      .radius = Style::scaledRadius(kLoginBoxRadius),
      .softness = 1.0f,
      .borderWidth = Style::borderWidth(),
  };
  m_loginPanel->setPosition(boxX, boxY);
  m_loginPanel->setSize(boxWidth, boxHeight);
  m_loginPanel->setStyle(boxStyle);

  m_passwordField->setPlaceholder("Password");
  m_passwordField->setCenteredText(true);
  m_passwordField->setSize(boxWidth - padding * 2.0f, 0.0f);
  m_passwordField->setPosition(boxX + padding, boxY + padding);
  m_passwordField->layout(*renderer);

  // Status (wrong password, ...) in a box of its own just above the login box, like the lock screen's
  if (m_lockscreenStatusBox == nullptr) {
    auto statusBox = std::make_unique<Box>();
    m_lockscreenStatusBox = statusBox.get();
    m_lockscreenStatusBox->setZIndex(1);
    m_root.addChild(std::move(statusBox));
  }
  const bool hasStatus = !m_status.empty();
  m_lockscreenStatusBox->setVisible(hasStatus);
  m_statusLabel->setVisible(hasStatus);
  if (hasStatus) {
    const float statusPad = Style::spaceMd();
    m_statusLabel->setMaxWidth(boxWidth - statusPad * 2.0f);
    m_statusLabel->measure(*renderer);
    const float statusHeight = m_statusLabel->height() + statusPad * 2.0f;
    const float statusY = boxY - Style::spaceSm() - statusHeight;
    m_lockscreenStatusBox->setPosition(boxX, statusY);
    m_lockscreenStatusBox->setSize(boxWidth, statusHeight);
    m_lockscreenStatusBox->setStyle(boxStyle);
    m_statusLabel->setPosition(std::round(boxX + (boxWidth - m_statusLabel->width()) * 0.5f), statusY + statusPad);
  }

  // Clock and date, centred where the lock screen has its widgets
  applyFontFromEnv(m_clockTimeLabel, "NOCTALIA_GREETER_CLOCK_FONT");
  applyFontFromEnv(m_clockDateLabel, "NOCTALIA_GREETER_DATE_FONT");
  centerLabelAt(*renderer, m_clockTimeLabel, ox, sw, oy + sh * envFraction("NOCTALIA_GREETER_CLOCK_Y", 0.27f));
  centerLabelAt(*renderer, m_clockDateLabel, ox, sw, oy + sh * envFraction("NOCTALIA_GREETER_DATE_Y", 0.33f));
}
