#pragma once

#include <algorithm>
#include <chrono>

namespace KWin::WindowsPointer
{
class RepeatedScroll
{
public:
    double apply(double delta, std::chrono::microseconds time)
    {
        if (delta == 0) {
            if (m_active) {
                m_stoppedAt = time;
                m_active = false;
            }
            return delta;
        }

        const int direction = delta > 0 ? 1 : -1;
        if (direction != m_direction) {
            m_gain = 1.0;
            m_direction = direction;
        } else if (!m_active) {
            const auto gap = time - m_stoppedAt;
            m_gain = gap >= std::chrono::microseconds::zero() && gap <= std::chrono::milliseconds(300)
                ? std::min(m_gain + 0.25, 2.0)
                : 1.0;
        }
        m_active = true;
        return delta * m_gain;
    }

private:
    std::chrono::microseconds m_stoppedAt{};
    double m_gain = 1.0;
    int m_direction = 0;
    bool m_active = false;
};
}
