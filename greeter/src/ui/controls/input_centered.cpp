// yoake: an Input whose text (placeholder, typed text or password mask) sits centred in the field, with no reveal
// button, like the password field of Noctalia's lock screen. Text too wide for the field scrolls as usual.

#include "ui/controls/input.h"

#include "render/scene/glyph_node.h"
#include "ui/controls/label.h"

#include <algorithm>
#include <cmath>

void Input::setCenteredText(bool centered) {
  if (m_centeredText == centered) {
    return;
  }
  m_centeredText = centered;
  markLayoutDirty();
}

void Input::applyCenteredText() {
  if (!m_centeredText || m_textViewport == nullptr) {
    return;
  }

  if (m_revealIcon != nullptr && m_revealArea != nullptr) {
    m_revealIcon->setVisible(false);
    m_revealArea->setEnabled(false);
  }

  // The viewport moves right by half the room the text leaves; it keeps its right edge
  float contentWidth = 0.0f;
  if (!m_value.empty() && !m_stopX.empty()) {
    contentWidth = m_stopX.back();
  } else if (m_label != nullptr) {
    contentWidth = m_label->width();
  }
  const float viewportWidth = m_textViewport->width();
  const float room = viewportWidth - contentWidth - 1.0f;
  if (room <= 0.0f) {
    return;
  }
  const float shift = std::round(room * 0.5f);
  m_textViewport->setPosition(m_textViewport->x() + shift, m_textViewport->y());
  m_textViewport->setSize(viewportWidth - shift, m_textViewport->height());
}
