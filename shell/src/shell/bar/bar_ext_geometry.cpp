// yoake: Bar's extra methods for noctalia.ext.barGeometry / ext.watchBar (declared at the end of the class in bar.h).

#include "compositors/compositor_platform.h"
#include "scripting/luau_ext.h"
#include "shell/bar/bar.h"
#include "ui/controls/box.h"
#include "wayland/wayland_connection.h"

#include <algorithm>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace {

  // What every ext.watchBar last got (main thread; there is one Bar).
  std::vector<scripting::ext::BarGeometry>& lastGeometry() {
    static std::vector<scripting::ext::BarGeometry> last;
    return last;
  }

  // The layer the bar is on now (Bar's effectiveBarLayer: an Auto bar rises to Overlay with its attached panel).
  std::string layerName(const BarInstance& instance) {
    const auto& layer = instance.barConfig.layer;
    if (layer == "auto") {
      return instance.attachedPanelOpen || instance.autoLayerDemotionPending ? "overlay" : "top";
    }
    return layer == "overlay" ? "overlay" : "top";
  }

  // The surface's top-left corner on its output, from its anchors and margins (as surfaceRectsForOutput).
  std::pair<float, float> surfaceOrigin(const BarInstance& instance) {
    const auto& surface = *instance.surface;
    const std::uint32_t anchor = surface.anchor();
    const bool left = (anchor & LayerShellAnchor::Left) != 0;
    const bool right = (anchor & LayerShellAnchor::Right) != 0;
    const bool top = (anchor & LayerShellAnchor::Top) != 0;
    const bool bottom = (anchor & LayerShellAnchor::Bottom) != 0;
    const auto width = static_cast<std::int32_t>(surface.width());
    const auto height = static_cast<std::int32_t>(surface.height());
    std::int32_t x = surface.marginLeft();
    std::int32_t y = surface.marginTop();
    if (right && !left) {
      x = std::max(0, instance.outputLogicalWidth - surface.marginRight() - width);
    }
    if (bottom && !top) {
      y = std::max(0, instance.outputLogicalHeight - surface.marginBottom() - height);
    }
    return {static_cast<float>(x), static_cast<float>(y)};
  }

} // namespace

std::vector<scripting::ext::BarGeometry> Bar::extGeometry() const {
  std::vector<scripting::ext::BarGeometry> bars;
  for (const auto& instance : m_instances) {
    if (instance == nullptr || instance->surface == nullptr || instance->bg == nullptr || instance->surface->width() == 0
        || instance->surface->height() == 0) {
      continue;
    }
    // The background box is the bar's visual rect: the body plus the concave corners' flare (its style's inset).
    const Box& bg = *instance->bg;
    const auto& style = bg.style();
    const auto [originX, originY] = surfaceOrigin(*instance);
    scripting::ext::BarGeometry bar;
    if (m_platform != nullptr) {
      if (const auto* output = m_platform->findOutputByWl(instance->output); output != nullptr) {
        bar.output = output->connectorName;
      }
    }
    bar.bar = instance->barConfig.name;
    bar.position = instance->barConfig.position;
    bar.layer = layerName(*instance);
    bar.x = originX + bg.x() + style.logicalInset.left;
    bar.y = originY + bg.y() + style.logicalInset.top;
    bar.width = bg.width() - style.logicalInset.left - style.logicalInset.right;
    bar.height = bg.height() - style.logicalInset.top - style.logicalInset.bottom;
    bar.radiusTopLeft = style.radius.tl;
    bar.radiusTopRight = style.radius.tr;
    bar.radiusBottomRight = style.radius.br;
    bar.radiusBottomLeft = style.radius.bl;
    bar.concaveTopLeft = style.corners.tl == CornerShape::Concave;
    bar.concaveTopRight = style.corners.tr == CornerShape::Concave;
    bar.concaveBottomRight = style.corners.br == CornerShape::Concave;
    bar.concaveBottomLeft = style.corners.bl == CornerShape::Concave;
    bar.visible = instanceEffectivelyVisible(*instance);
    bar.autoHide = instance->barConfig.autoHide || instance->barConfig.smartAutoHide;
    bars.push_back(std::move(bar));
  }
  return bars;
}

void Bar::extNoteGeometry() const {
  auto bars = extGeometry();
  if (bars == lastGeometry()) {
    return;
  }
  lastGeometry() = std::move(bars);
  scripting::ext::barGeometryChanged(lastGeometry());
}
