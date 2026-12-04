#pragma once

#include <QPointer>
#include <QTimer>

#include <chrono>

namespace KWin
{
class InputDevice;
class SeatInterface;
class SurfaceInterface;
class Window;
struct PointerAxisEvent;

namespace WindowsPointer
{
class KonsoleScroll
{
public:
    KonsoleScroll();
    bool handle(SeatInterface *seat, const PointerAxisEvent &event);
    void cancel();

private:
    bool hasTarget() const;
    void advance();

    QTimer m_timer;
    QPointer<SeatInterface> m_seat;
    QPointer<SurfaceInterface> m_surface;
    QPointer<Window> m_window;
    QPointer<InputDevice> m_device;
    std::chrono::microseconds m_lastSample{};
    std::chrono::steady_clock::time_point m_lastTick;
    std::chrono::steady_clock::time_point m_started;
    double m_speed = 0;
    double m_lastDelta = 0;
    bool m_inverted = false;
};
}
}
