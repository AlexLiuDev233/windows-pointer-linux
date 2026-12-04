#include "adapter.h"
#include "konsole_scroll.h"

#include "backends/libinput/device.h"
#include "core/output.h"
#include "effect/effecthandler.h"
#include "input_event.h"
#include "pointer_input.h"
#include "wayland/seat.h"
#include "wayland/surface.h"
#include "wayland_server.h"
#include "window.h"
#include "windows_pointer/engine.hpp"
#include "workspace.h"

#include <KConfigGroup>
#include <KSharedConfig>
#include <QDebug>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <optional>

namespace KWin::WindowsPointer
{
namespace
{
using namespace std::chrono_literals;

std::optional<windows_pointer::Engine> loadEngine()
{
    const KConfigGroup config(KSharedConfig::openConfig(QStringLiteral("kwinrc")), QStringLiteral("WindowsPointer"));
    if (!config.readEntry("Enabled", false)) {
        return std::nullopt;
    }

    windows_pointer::Settings settings;
    const auto speed = config.readEntry("PointerSpeed", QStringLiteral("10/20")).toStdString();
    if (const auto parsed = windows_pointer::parsePointerSpeed(speed)) {
        settings.pointerSpeed = *parsed;
    } else {
        qWarning() << "WindowsPointer: invalid PointerSpeed, using 10/20";
    }
    settings.enhancePointerPrecision = config.readEntry("EnhancePointerPrecision", true);
    return windows_pointer::Engine(settings);
}

std::optional<windows_pointer::Engine> &engine()
{
    static auto instance = loadEngine();
    return instance;
}

bool isRawCount(double value)
{
    return std::isfinite(value) && std::trunc(value) == value
        && value >= std::numeric_limits<std::int32_t>::min()
        && value <= std::numeric_limits<std::int32_t>::max();
}

bool konsoleScrollEnabled()
{
    static const bool enabled = KConfigGroup(KSharedConfig::openConfig(QStringLiteral("kwinrc")), QStringLiteral("WindowsPointer"))
                                    .readEntry("KonsoleKineticScroll", false);
    return enabled;
}
}

bool handlesDevice(InputDevice *device)
{
    if (!engine()) {
        return false;
    }
    const auto *mouse = qobject_cast<LibInput::Device *>(device);
    return mouse && mouse->isPhysicalMouse();
}

bool repeatedScrollEnabled()
{
    static const bool enabled = KConfigGroup(KSharedConfig::openConfig(QStringLiteral("kwinrc")), QStringLiteral("WindowsPointer"))
                                    .readEntry("RepeatedTouchpadScroll", false);
    return enabled;
}

QPointF desktopDelta(const QPointF &delta, const QPointF &raw, const QPointF &position, InputDevice *device)
{
    if (!handlesDevice(device) || !isRawCount(raw.x()) || !isRawCount(raw.y())) {
        return delta;
    }

    static bool firstReport = true;
    if (firstReport) {
        const auto settings = engine()->settings();
        qInfo() << "WindowsPointer: processing mouse reports at"
                << static_cast<int>(settings.pointerSpeed) << "/20, EPP" << settings.enhancePointerPrecision;
        firstReport = false;
    }

    const auto *output = workspace() ? workspace()->outputAt(position) : nullptr;
    const auto dpi = windows_pointer::displayDpiFromScale(output ? output->scale() : 1.0);
    const auto motion = engine()->apply({static_cast<std::int32_t>(raw.x()), static_cast<std::int32_t>(raw.y())}, dpi);
    return QPointF(motion.x, motion.y);
}

KonsoleScroll::KonsoleScroll()
{
    m_timer.setTimerType(Qt::PreciseTimer);
    m_timer.setInterval(16ms);
    QObject::connect(&m_timer, &QTimer::timeout, &m_timer, [this] { advance(); });
}

bool KonsoleScroll::handle(SeatInterface *seat, const PointerAxisEvent &event)
{
    if (!konsoleScrollEnabled()) {
        return false;
    }

    if (event.orientation == Qt::Horizontal && event.delta == 0 && event.source == PointerAxisSource::Finger) {
        return false;
    }
    const auto *device = qobject_cast<LibInput::Device *>(event.device);
    auto *window = input()->pointer()->focus();
    auto *surface = seat->focusedPointerSurface();
    if (event.delta != 0 && m_timer.isActive()) {
        cancel();
    }
    if (event.source != PointerAxisSource::Finger || !device || !device->isTouchpad() || !device->isScrollTwoFinger()
        || event.buttons || event.modifiers || !surface || !window || !window->surface()
        || surface->client() != window->surface()->client() || window->desktopFileName() != QStringLiteral("org.kde.konsole")) {
        cancel();
        return false;
    }
    if (event.orientation != Qt::Vertical) {
        return false;
    }

    const bool sameStroke = m_window == window && m_surface == surface && m_device == event.device;
    const auto gap = event.timestamp - m_lastSample;
    if (event.delta == 0) {
        if (sameStroke && !m_timer.isActive() && gap >= 0us && gap <= 100ms && std::abs(m_speed) >= 100) {
            m_started = m_lastTick = std::chrono::steady_clock::now();
            m_timer.start();
            return true;
        }
        cancel();
        return false;
    }

    if (sameStroke && gap > 0us && gap <= 80ms && (event.delta > 0) == (m_lastDelta > 0)) {
        const double speed = std::clamp(event.delta / std::chrono::duration<double>(gap).count(), -2000.0, 2000.0);
        m_speed = m_speed == 0 ? speed : 0.55 * m_speed + 0.45 * speed;
    } else {
        m_speed = 0;
    }
    m_lastDelta = event.delta;
    m_lastSample = event.timestamp;
    m_seat = seat;
    m_surface = surface;
    m_window = window;
    m_device = event.device;
    m_inverted = event.inverted;
    return false;
}

bool KonsoleScroll::hasTarget() const
{
    return m_seat && m_surface && m_window && waylandServer() && !waylandServer()->isScreenLocked()
        && input() && input()->pointer()->focus() == m_window && m_seat->focusedPointerSurface() == m_surface;
}

void KonsoleScroll::cancel()
{
    if (m_timer.isActive()) {
        m_timer.stop();
        if (hasTarget()) {
            m_seat->notifyPointerAxis(Qt::Vertical, 0, 0, PointerAxisSource::Finger, m_inverted);
            m_seat->notifyPointerFrame();
        }
    }
    m_speed = 0;
    m_window.clear();
    m_surface.clear();
    m_device.clear();
}

void KonsoleScroll::advance()
{
    const auto now = std::chrono::steady_clock::now();
    const auto elapsed = now - m_lastTick;
    if (!hasTarget() || !m_device || m_seat->isDrag() || input()->isSelectingWindow() || input()->keyboardModifiers()
        || (effects && effects->isMouseInterception())
        || elapsed > 50ms || now - m_started >= 420ms || std::abs(m_speed) < 18) {
        cancel();
        return;
    }

    const double decay = std::exp(-std::chrono::duration<double>(elapsed).count() / 0.095);
    const double delta = m_speed * 0.095 * (1 - decay);
    m_speed *= decay;
    m_lastTick = now;
    const auto timestamp = std::chrono::duration_cast<std::chrono::microseconds>(now.time_since_epoch());
    m_seat->setTimestamp(std::max(timestamp, std::chrono::duration_cast<std::chrono::microseconds>(m_seat->timestamp())));
    m_seat->notifyPointerAxis(Qt::Vertical, delta, 0, PointerAxisSource::Finger, m_inverted);
    m_seat->notifyPointerFrame();
}
}
